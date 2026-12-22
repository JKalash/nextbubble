FROM node:24-alpine3.25@sha256:0b019592717d952c939500c73f855a8441f7b6d0b9ad4b4cdcaf086c7de477c4 AS deps
WORKDIR /app
COPY package.json package-lock.json ./
# The private pilot has no sales. Exclude the optional StoreKit verifier.
RUN npm ci --omit=dev --omit=optional --ignore-scripts --no-audit --no-fund

# Keep build tooling and its dependency tree out of the serving image.
FROM alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc
RUN apk add --no-cache libstdc++ \
    && addgroup -g 1000 node && adduser -D -u 1000 -G node node
COPY --from=deps /usr/local/bin/node /usr/local/bin/node
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY package.json package-lock.json ./
COPY ai.mjs apple.mjs config.mjs free-allowance.json http.mjs practice-proof.mjs revenuecat.mjs revenuecat-provider.mjs store.mjs render.mjs report.mjs server.mjs ./
USER node
ENV NODE_ENV=production PORT=8080 BIND_ADDRESS=0.0.0.0
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=4s --retries=3 CMD ["node","-e","require('node:http').get('http://127.0.0.1:8080/ready',{signal:AbortSignal.timeout(2500)},r=>process.exit(r.statusCode===200?0:1)).on('error',()=>process.exit(1))"]
CMD ["node","server.mjs"]
