# Production web build for Railway: export the Expo web bundle, then serve it with Caddy.
FROM node:24-slim AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
# Railway passes service variables as build args; EXPO_PUBLIC_* get inlined into the bundle here.
ARG EXPO_PUBLIC_API_BASE_URL
ARG EXPO_PUBLIC_APP_URL
RUN npx expo export --platform web

FROM caddy:2-alpine
COPY Caddyfile /etc/caddy/Caddyfile
COPY --from=build /app/dist /srv
