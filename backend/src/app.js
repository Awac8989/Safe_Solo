const cors = require('cors');
const express = require('express');

const { apiRouter } = require('./routes');
const adminPortalRoutes = require('./routes/adminPortalRoutes');
const momentRoutes = require('./routes/momentRoutes');
const { errorHandler, notFoundHandler } = require('./middleware/errorHandler');

const app = express();

app.use(
  cors({
    origin: true,
    credentials: true,
  }),
);
app.use(express.json());
const path = require('path');
const storageService = require('./services/storageService');
app.use('/uploads', express.static(path.join(__dirname, '../uploads')));
app.use('/uploads', storageService.createUploadProxyMiddleware());

app.get('/api/health', (_req, res) => {
  res.json({ status: 'ok', service: 'safesolo-backend' });
});

app.use('/api', apiRouter);
app.use('/api/v1/moments', momentRoutes);
app.use('/api/admin', adminPortalRoutes);
app.use(notFoundHandler);
app.use(errorHandler);

module.exports = { app };
