// The MyUni API on Vercel: a Node port of backend/MyUni.API (DashboardDb.cs), calling the same dbo.Dashboard_MyUni_* procedures.
// Files under api/_lib are not served as functions (the leading underscore keeps them private).
//
// Settings (Vercel project env vars, or ../.env locally):
//   DB_SERVER, DB_PORT, DB_USER, DB_PASSWORD, DB_DATABASE, DB_ENCRYPT, DB_TRUST_CERT
//   DB_COMMAND_TIMEOUT_SECONDS (default 120), DB_REQUIRE_APPROVED_RECEIPTS (default true; false only for a test database)
import sql from 'mssql'

const env = process.env
const FILTERS = 'dbo.Dashboard_MyUni_Filters'
const COMMON = ['CompanyId', 'BranchId', 'FacultyId', 'DepartmentId', 'DegreeId', 'SemesterId', 'StartDate', 'EndDate']

/** Where a list or portion lives: its procedure, the parameters it declares, and the extra flags it takes. */
const TARGETS = {
  // Filter lists: one procedure, the list picked by @Section
  Companies: { proc: FILTERS, params: [], section: true },
  Branches: { proc: FILTERS, params: ['CompanyId'], section: true },
  Faculties: { proc: FILTERS, params: ['CompanyId'], section: true },
  Departments: { proc: FILTERS, params: ['CompanyId', 'FacultyId'], section: true },
  Degrees: { proc: FILTERS, params: ['CompanyId', 'BranchId', 'FacultyId', 'DepartmentId'], section: true },
  Semesters: { proc: FILTERS, params: ['CompanyId', 'BranchId'], section: true },
  EmployeeDepartments: { proc: FILTERS, params: ['CompanyId', 'BranchId'], section: true },

  // Data portions
  Summary: { proc: 'dbo.Dashboard_MyUni_StudentSummary', params: COMMON, approved: true },
  Registrations: { proc: 'dbo.Dashboard_MyUni_Registrations', params: COMMON },
  Admissions: { proc: 'dbo.Dashboard_MyUni_Admissions', params: COMMON },
  Applications: { proc: 'dbo.Dashboard_MyUni_Applications', params: COMMON },
  Sections: { proc: 'dbo.Dashboard_MyUni_Sections', params: COMMON },
  Teachers: { proc: 'dbo.Dashboard_MyUni_Teachers', params: COMMON },
  Results: { proc: 'dbo.Dashboard_MyUni_Results', params: COMMON },
  Collections: { proc: 'dbo.Dashboard_MyUni_Collections', params: COMMON, approved: true },
  Receivables: { proc: 'dbo.Dashboard_MyUni_Receivables', params: COMMON },
  Defaulters: { proc: 'dbo.Dashboard_MyUni_Defaulters', params: COMMON },
  Installments: { proc: 'dbo.Dashboard_MyUni_Installments', params: COMMON },
  Discounts: { proc: 'dbo.Dashboard_MyUni_Discounts', params: COMMON },

  // HR portions
  Employees: { proc: 'dbo.Dashboard_MyUni_Employees', params: COMMON },
  SalaryStructure: { proc: 'dbo.Dashboard_MyUni_SalaryStructure', params: COMMON },
  SalarySheet: { proc: 'dbo.Dashboard_MyUni_SalarySheet', params: COMMON },
  Attendance: { proc: 'dbo.Dashboard_MyUni_Attendance', params: COMMON },
}

/** SQL type of each parameter, so a null still goes as the right type. */
const TYPES = {
  CompanyId: sql.Int, BranchId: sql.Int, DepartmentId: sql.Int,
  FacultyId: sql.UniqueIdentifier, DegreeId: sql.UniqueIdentifier, SemesterId: sql.UniqueIdentifier,
  StartDate: sql.Date, EndDate: sql.Date,
}

/** The canonical name of a section, matched case-insensitively (as the .NET API did); undefined if unknown. */
export const sectionName = (name) => Object.keys(TARGETS).find((k) => k.toLowerCase() === String(name).toLowerCase())

const configured = () => Boolean(env.DB_SERVER && env.DB_USER && env.DB_DATABASE)

// One pool per warm function instance, reused across requests.
let poolPromise
function pool() {
  if (!configured()) throw new Error('Database settings (DB_SERVER, DB_USER, DB_PASSWORD, DB_DATABASE) are missing.')
  poolPromise ??= new sql.ConnectionPool({
    server: env.DB_SERVER,
    port: Number(env.DB_PORT || 1433),
    user: env.DB_USER,
    password: env.DB_PASSWORD,
    database: env.DB_DATABASE,
    options: {
      encrypt: env.DB_ENCRYPT === 'true',
      trustServerCertificate: env.DB_TRUST_CERT !== 'false',
      useUTC: true, // read datetimes as their wall-clock value; see toJsonValue
    },
    connectionTimeout: 15000,
    requestTimeout: Number(env.DB_COMMAND_TIMEOUT_SECONDS || 120) * 1000,
    pool: { max: 5, min: 0, idleTimeoutMillis: 30000 },
  }).connect().catch((e) => { poolPromise = undefined; throw e })
  return poolPromise
}

/** Dates go out as the .NET API sent them: wall-clock time with no zone ("2024-01-05T00:00:00"). Bigints as numbers. */
function toJsonValue(v, type) {
  if (v instanceof Date) return v.toISOString().replace(/\.000Z$|Z$/, '')
  if (type === sql.BigInt && typeof v === 'string') return Number(v)
  return v
}

/**
 * Runs a list or portion and returns its rows as objects with camelCased keys.
 * args: { CompanyId, FacultyId, ... }; only the parameters this procedure declares are sent.
 */
export async function sectionRows(section, args = {}) {
  const target = TARGETS[section]
  if (!target) throw new Error(`Unknown section '${section}'.`)

  const req = (await pool()).request()
  for (const name of target.params) {
    if (name in args) req.input(name, TYPES[name], args[name])
  }
  if (target.section) req.input('Section', sql.VarChar(30), section)
  if (target.approved) req.input('RequireApproved', sql.Bit, env.DB_REQUIRE_APPROVED_RECEIPTS !== 'false')

  const result = await req.execute(target.proc)
  const recordset = result.recordset ?? []
  const columns = recordset.columns ?? {}
  return recordset.map((row) => {
    const out = {}
    for (const [k, v] of Object.entries(row)) {
      out[k ? k[0].toLowerCase() + k.slice(1) : k] = v == null ? null : toJsonValue(v, columns[k]?.type)
    }
    return out
  })
}

/** Says why the database part is or is not working, for /api/health/db. Gives the kind of problem only, no server details. */
export async function diagnose() {
  if (!configured()) {
    return { database: 'not configured', detail: 'DB_SERVER, DB_USER, DB_PASSWORD or DB_DATABASE is missing from the Vercel environment variables.' }
  }
  const expected = [...new Set(Object.values(TARGETS).map((t) => t.proc.replace('dbo.', '')))].sort()
  try {
    const req = (await pool()).request()
    const names = expected.map((n, i) => { req.input(`n${i}`, sql.NVarChar(128), n); return `@n${i}` }).join(',')
    const found = new Set((await req.query(
      `SELECT name FROM sys.procedures WHERE schema_id = SCHEMA_ID('dbo') AND name IN (${names})`,
    )).recordset.map((r) => r.name.toLowerCase()))
    const missing = expected.filter((n) => !found.has(n.toLowerCase()))
    return {
      database: 'connected',
      procedures: `${found.size} of ${expected.length} found`,
      detail: missing.length === 0
        ? 'Everything the dashboard needs is in place.'
        : 'Some procedures are missing from this database, or this login may not run them. Run all.txt on the database the settings name.',
      missing,
    }
  } catch (e) {
    const n = e?.originalError?.info?.number ?? e?.number
    const code = e?.code
    const detail = n === 18456 ? 'login failed: DB_USER or DB_PASSWORD is wrong'
      : n === 4060 ? 'the login worked but the database named in DB_DATABASE cannot be opened'
      : [229, 230, 297].includes(n) ? 'this login is not permitted to read what the check needs'
      : ['ESOCKET', 'ETIMEOUT', 'ECONNCLOSED'].includes(code) ? 'the SQL Server cannot be reached: check DB_SERVER, DB_PORT and that its firewall lets Vercel in'
      : 'the SQL Server answered with an error'
    return { database: 'failed', detail, sqlErrorNumber: n ?? null, code: code ?? null }
  }
}

// ---- Query-string parsing, matching the .NET binders ----

export class BadRequest extends Error {}

const one = (v) => (Array.isArray(v) ? v[0] : v)

/** int: missing or empty = 0 (all); not an integer = 400. */
export function intParam(query, name) {
  const v = one(query[name])
  if (v === undefined || v === '') return 0
  if (!/^-?\d+$/.test(v)) throw new BadRequest(`'${name}' must be a whole number.`)
  return Number(v)
}

const GUID = /^[{(]?[0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{12}[)}]?$/i

/** guid: missing, empty or malformed = null (all). */
export function guidParam(query, name) {
  const v = one(query[name])
  return v && GUID.test(v) ? v.replace(/[{}()]/g, '') : null
}

/** date: missing or empty = null (all); unreadable = 400. Only the date part is used. */
export function dateParam(query, name) {
  const v = one(query[name])
  if (v === undefined || v === '') return null
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(v)
  const d = m && new Date(Date.UTC(+m[1], +m[2] - 1, +m[3]))
  if (!d || Number.isNaN(d.getTime()) || d.getUTCDate() !== +m[3]) throw new BadRequest(`'${name}' must be a date (yyyy-mm-dd).`)
  return d
}

/** Wraps a handler: GET only, 400 for bad input, a plain 500 (details only in the function log) for anything else. */
export function handler(fn) {
  return async (req, res) => {
    if (req.method !== 'GET') {
      res.setHeader('Allow', 'GET')
      return res.status(405).json({ error: 'Only GET is supported.' })
    }
    try {
      res.setHeader('Cache-Control', 'no-store')
      const body = await fn(req.query ?? {}, req)
      if (body?.status && body.body !== undefined) return res.status(body.status).json(body.body)
      return res.status(200).json(body)
    } catch (e) {
      if (e instanceof BadRequest) return res.status(400).json({ title: e.message, status: 400 })
      console.error('Request failed:', req.url, e)
      return res.status(500).json({ title: 'An error occurred while processing your request.', status: 500 })
    }
  }
}
