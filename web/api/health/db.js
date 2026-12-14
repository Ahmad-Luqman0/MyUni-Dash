// GET /api/health/db: whether the database is configured and reachable and has the dashboard procedures.
import { handler, diagnose } from '../_lib/db.js'

export default handler(diagnose)
