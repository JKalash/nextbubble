// Initial provisioning only. Once any provider credential is supplied, use
// the normal server and fail startup on incomplete or invalid configuration.
import pg from 'pg'
import http from 'node:http'
import { serviceConfig } from './config.mjs'

const env = process.env
if (['APPLE_SIGN_IN_KEY_ID','APPLE_SIGN_IN_KEY_BASE64','OPENAI_API_KEY'].some(k => k in env)) {
  await import('./server.mjs')
} else {
  const {ssl} = serviceConfig(env)
  const client = new pg.Client({connectionString:env.DATABASE_URL, ssl, connectionTimeoutMillis:15000})
  try {
    await client.connect()
    const result = await client.query(`SELECT current_user='nb_runtime' AND
      has_table_privilege('accounts','INSERT') AND NOT has_table_privilege('pilot_access','UPDATE') AS ok`)
    if (!result.rows[0].ok) throw Error()
  } catch {
    throw Error('Beta database or role check failed')
  } finally {
    await client.end()
  }
  console.log('Database verified. Waiting for provider credentials.')
  http.createServer((req,res) => {
    res.writeHead(req.url === '/health' ? 200 : 503, {'Cache-Control':'no-store'})
    res.end('Beta enrollment pending')
  }).listen(Number(env.PORT), '0.0.0.0')
}
