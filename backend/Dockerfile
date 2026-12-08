# Dockerfile for SafeSolo Backend (Production / Azure VM & Azure Container Apps)
FROM node:20-alpine

# Set working directory
WORKDIR /app

# Install curl for container HEALTHCHECK
RUN apk add --no-cache curl

# Copy dependency specifications
COPY package*.json ./

# Install production dependencies
RUN npm ci --omit=dev

# Copy application source code
COPY . .

# Ensure upload fallback directories exist & grant non-root ownership
RUN mkdir -p uploads/kyc uploads/voices uploads/accidents && chown -R node:node /app

# Expose backend port
EXPOSE 4000

# Health check
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD curl -fsS http://localhost:4000/api/health || exit 1

# Environment defaults
ENV NODE_ENV=production
ENV PORT=4000

# Drop root privileges (Nhóm 59 P1-3)
USER node

# Start server
CMD ["node", "server.js"]
