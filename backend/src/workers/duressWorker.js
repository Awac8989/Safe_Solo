const { Queue, Worker, JobScheduler } = require('bullmq');
const redis = require('../config/redis');
const User = require('../models/User');
const RescueIncident = require('../models/RescueIncident');
const SecuritySetting = require('../models/SecuritySetting');
const Vault = require('../models/Vault');
const { ACTIVE_INCIDENT_STATUSES } = require('../constants/incidentStates');
const { evaluateCheckinEscalation } = require('../services/checkinPolicyService');
const { acquireLockWithToken, releaseLockWithToken } = require('../lib/distributedLock');
const emergencyService = require('../services/emergencyService');
const vaultService = require('../services/vaultService');
const systemLogService = require('../services/systemLogService');

const queueName = 'duress';

let duressQueue = null;
let jobScheduler = null;

async function monitorCheckinsJob(now = new Date()) {
  const users = await User.find({
    isActive: { $ne: false },
    checkinEnabled: { $ne: false },
    nextDeadline: { $lt: now },
    role: { $in: ['user', 'hero'] },
  });

  let processed = 0;
  for (const user of users) {
    // Nhóm 61 (P0-A4): Tôn trọng 100% checkinPolicyService (quietHours, PAUSED, DORMANT, DISABLED)
    const evalRes = evaluateCheckinEscalation(user, now);
    if (!['WELFARE_CHECK', 'ESCALATED_SOS', 'VAULT_72H'].includes(evalRes.stage)) {
      continue;
    }

    // Tránh báo động trùng kép khi DeadManWorker đã gửi Welfare Check / SOS trong cùng chu kỳ
    const alreadyHandledByDeadman =
      process.env.ENABLE_LEGACY_DURESS_MONITOR !== 'true' &&
      ((user.lastWelfareCheckAt &&
        (!user.lastCheckinTime || new Date(user.lastWelfareCheckAt) >= new Date(user.lastCheckinTime))) ||
        user.checkinStage === 'WELFARE_CHECK' ||
        user.checkinStage === 'ESCALATED_SOS');
    if (alreadyHandledByDeadman) {
      continue;
    }

    const activeIncident = await RescueIncident.findOne({
      victimId: user._id,
      status: { $in: ACTIVE_INCIDENT_STATUSES },
    });
    if (activeIncident) {
      continue;
    }

    const lockKey = `deadman:lock:${user._id}`;
    const lock = await acquireLockWithToken(lockKey, 240000, redis);
    if (!lock.acquired) {
      continue;
    }

    try {
      if (Number(user.deadmanStage || 0) >= 1) {
        continue;
      }

      // Atomic CAS: chỉ chuyển deadmanStage -> 1 nếu user chưa điểm danh lại đồng thời
      const casFilter = {
        _id: user._id,
        $or: [{ deadmanStage: { $lt: 1 } }, { deadmanStage: { $exists: false } }],
        lastCheckinTime: user.lastCheckinTime ?? null,
      };
      const claimed = await User.findOneAndUpdate(
        casFilter,
        {
          $set: {
            deadmanStage: 1,
            deadmanEscalationTriggeredAt: now,
          },
        },
        { new: true },
      );
      if (!claimed) {
        continue;
      }

      await emergencyService.notifyGuardians(claimed, 1);
      processed += 1;

      if (duressQueue) {
        await duressQueue.add(
          'escalate-user',
          { userId: user._id },
          {
            delay: 5 * 60 * 1000,
            jobId: `deadman-escalate-${user._id}`,
            removeOnComplete: true,
            removeOnFail: false,
          },
        );
      }

      await systemLogService.createLog({
        actionType: 'DEADMAN_LEVEL_1_SENT',
        description: `Level 1 dead man alert queued for user ${user._id}`,
      });
    } catch (error) {
      await systemLogService.createLog({
        actionType: 'DEADMAN_MONITOR_ERROR',
        description: `Failed to process dead man check for user ${user._id}: ${error.message}`,
      });
    } finally {
      await releaseLockWithToken(lockKey, lock.token, redis);
    }
  }
  return processed;
}

async function escalateUserJob(data) {
  const { userId } = data;
  const now = new Date();
  const user = await User.findById(userId);

  if (!user) {
    await systemLogService.createLog({
      actionType: 'DEADMAN_ESCALATION_MISSING_USER',
      description: `Escalation job skipped because user ${userId} was not found`,
    });
    return;
  }

  const evalRes = evaluateCheckinEscalation(user, now);
  if (!['WELFARE_CHECK', 'ESCALATED_SOS', 'VAULT_72H'].includes(evalRes.stage)) {
    return;
  }

  if (Number(user.deadmanStage || 0) !== 1) {
    return;
  }

  if (user.nextDeadline && user.nextDeadline > now) {
    return;
  }

  const activeIncident = await RescueIncident.findOne({
    victimId: userId,
    status: { $in: ACTIVE_INCIDENT_STATUSES },
  });

  if (activeIncident) {
    await systemLogService.createLog({
      actionType: 'DEADMAN_ESCALATION_ABORTED',
      description: `Escalation aborted for user ${userId} because an active incident already exists`,
    });
    return;
  }

  const claimed = await User.findOneAndUpdate(
    {
      _id: user._id,
      deadmanStage: 1,
      lastCheckinTime: user.lastCheckinTime ?? null,
    },
    {
      $set: {
        deadmanStage: 2,
        deadmanEscalationTriggeredAt: now,
      },
    },
    { new: true },
  );
  if (!claimed) {
    return;
  }

  await emergencyService.notifyGuardians(claimed, 2);

  await systemLogService.createLog({
    actionType: 'DEADMAN_LEVEL_2_SENT',
    description: `Level 2 dead man alert sent for user ${userId}`,
  });
}

async function autoWipeJob(now = new Date()) {
  const securitySettings = await SecuritySetting.find({
    autoWipeDays: { $gt: 0 },
  });
  if (!securitySettings.length) return 0;

  const userIds = [...new Set(securitySettings.map((s) => s.userId).filter(Boolean))];
  const users = await User.find({
    _id: { $in: userIds },
    isActive: { $ne: false },
    checkinEnabled: { $ne: false },
  });
  const userById = new Map(users.map((u) => [String(u._id), u]));

  let wipedCount = 0;
  for (const security of securitySettings) {
    const user = userById.get(String(security.userId));
    if (!user || !user.lastCheckinTime) {
      continue;
    }

    const pauseUntil = user.checkinPausedUntil ? new Date(user.checkinPausedUntil) : null;
    const sleepUntil = user.sleepModeUntil ? new Date(user.sleepModeUntil) : null;
    if ((pauseUntil && pauseUntil > now) || (sleepUntil && sleepUntil > now)) {
      continue;
    }

    const threshold = new Date(now.getTime() - Number(security.autoWipeDays) * 24 * 60 * 60 * 1000);
    if (new Date(user.lastCheckinTime) > threshold) {
      continue;
    }

    const vault = await Vault.findOne({ userId: user._id });
    if (!vault) {
      await systemLogService.createLog({
        actionType: 'AUTO_WIPE_SKIPPED',
        description: `No vault found for user ${user._id}, skipping auto-wipe`,
      });
      continue;
    }

    await vaultService.shredVaultForUser(user._id);
    security.lastAutoWipeDueAt = new Date();
    await security.save();
    wipedCount += 1;
    await systemLogService.createLog({
      actionType: 'AUTO_WIPE_EXECUTED',
      description: `User ${user._id} vault data shredded after ${security.autoWipeDays} days overdue`,
    });
  }
  return wipedCount;
}

function startDuressWorkers() {
  if (!redis) {
    // eslint-disable-next-line no-console
    console.log('[SafeSolo] Duress BullMQ workers skipped (Redis not configured, DeadMan worker active via native timer)');
    return;
  }

  try {
    duressQueue = new Queue(queueName, { connection: redis });
    jobScheduler = new JobScheduler(queueName, { connection: redis });

    // BullMQ v5: dùng `pattern` thay cho `cron` cũ
    const oneMinuteMonitor = {
      repeat: { pattern: '*/1 * * * *' },
      jobId: 'deadman-monitor-checkins',
      removeOnComplete: true,
      removeOnFail: false,
    };

    const dailyAutoWipe = {
      repeat: { pattern: '0 0 * * *' },
      jobId: 'deadman-auto-wipe',
      removeOnComplete: true,
      removeOnFail: false,
    };

    Promise.all([
      duressQueue.add('monitor-checkins', {}, oneMinuteMonitor),
      duressQueue.add('auto-wipe', {}, dailyAutoWipe),
    ]).catch((error) => {
      // eslint-disable-next-line no-console
      console.error('Failed to add repeatable duress jobs:', error.message);
    });

    new Worker(
      queueName,
      async (job) => {
        switch (job.name) {
          case 'monitor-checkins':
            await monitorCheckinsJob();
            break;
          case 'escalate-user':
            await escalateUserJob(job.data);
            break;
          case 'auto-wipe':
            await autoWipeJob();
            break;
          default:
            break;
        }
      },
      {
        connection: redis,
        lockDuration: 300000,
        concurrency: 1,
      },
    );

    // eslint-disable-next-line no-console
    console.log('Duress workers started (BullMQ v5 pattern + unified checkinPolicy)');
  } catch (error) {
    // eslint-disable-next-line no-console
    console.error('Failed to start duress BullMQ workers:', error.message);
  }
}

module.exports = {
  startDuressWorkers,
  monitorCheckinsJob,
  escalateUserJob,
  autoWipeJob,
};
