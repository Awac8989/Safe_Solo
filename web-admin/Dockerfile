# Multi-stage Dockerfile for SafeSolo Web Admin Portal (Azure VM / Azure Container Apps Nginx SPA)
FROM node:20-alpine AS builder

WORKDIR /app

COPY package*.json ./
RUN npm ci

COPY . .

ARG VITE_BACKEND_URL=/api
ARG VITE_PUBLIC_API_KEY=default-public-api-key-123
ARG VITE_MAPTILER_API_KEY=
ARG VITE_MAPTILER_STYLE=streets-v2
ARG VITE_BUILD_TARGET=azure-spa

ENV VITE_BACKEND_URL=$VITE_BACKEND_URL
ENV VITE_PUBLIC_API_KEY=$VITE_PUBLIC_API_KEY
ENV VITE_MAPTILER_API_KEY=$VITE_MAPTILER_API_KEY
ENV VITE_MAPTILER_STYLE=$VITE_MAPTILER_STYLE
ENV VITE_BUILD_TARGET=$VITE_BUILD_TARGET

RUN npm run build:azure

FROM nginx:1.27-alpine

RUN rm -f /etc/nginx/conf.d/default.conf
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /app/dist/client /usr/share/nginx/html

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1:80/healthz || exit 1
