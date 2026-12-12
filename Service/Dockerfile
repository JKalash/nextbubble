FROM node:24-bookworm-slim
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund && npm cache clean --force
COPY ai.mjs apple.mjs config.mjs http.mjs store.mjs server.mjs ./
USER node
ENV NODE_ENV=production PORT=8080 BIND_ADDRESS=0.0.0.0
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=4s --retries=3 CMD ["node","-e","fetch('http://127.0.0.1:8080/ready',{signal:AbortSignal.timeout(2500)}).then(r=>process.exit(r.ok?0:1))"]
CMD ["node","server.mjs"]
