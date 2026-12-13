FROM node:24-bookworm-slim@sha256:115c0283a4266dd3efe6c0cd3841738842d8fd66fb8b4fd2eebbaee2ff7d27b8
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund && npm cache clean --force
COPY ai.mjs apple.mjs config.mjs free-allowance.json http.mjs practice-proof.mjs store.mjs server.mjs ./
USER node
ENV NODE_ENV=production PORT=8080 BIND_ADDRESS=0.0.0.0
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=4s --retries=3 CMD ["node","-e","require('node:http').get('http://127.0.0.1:8080/ready',{signal:AbortSignal.timeout(2500)},r=>process.exit(r.statusCode===200?0:1)).on('error',()=>process.exit(1))"]
CMD ["node","server.mjs"]
