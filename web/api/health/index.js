// GET /api/health: the API itself is running. Does not touch the database.
import { handler } from '../_lib/db.js'

export default handler(async () => ({ status: 'ok' }))
