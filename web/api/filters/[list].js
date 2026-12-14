// GET /api/filters/{companies|branches|faculties|departments|degrees|semesters|employee-departments}
// Company first, then the other lists for the chosen company. Ints 0 or missing = all; guids missing = all.
import { handler, sectionRows, intParam, guidParam } from '../_lib/db.js'

const LISTS = {
  companies: () => ['Companies', {}],
  branches: (q) => ['Branches', { CompanyId: intParam(q, 'companyId') }],
  faculties: (q) => ['Faculties', { CompanyId: intParam(q, 'companyId') }],
  departments: (q) => ['Departments', { CompanyId: intParam(q, 'companyId'), FacultyId: guidParam(q, 'facultyId') }],
  degrees: (q) => ['Degrees', {
    CompanyId: intParam(q, 'companyId'), BranchId: intParam(q, 'branchId'),
    FacultyId: guidParam(q, 'facultyId'), DepartmentId: intParam(q, 'departmentId'),
  }],
  semesters: (q) => ['Semesters', { CompanyId: intParam(q, 'companyId'), BranchId: intParam(q, 'branchId') }],
  'employee-departments': (q) => ['EmployeeDepartments', { CompanyId: intParam(q, 'companyId'), BranchId: intParam(q, 'branchId') }],
}

export default handler(async (q) => {
  const list = LISTS[String(q.list).toLowerCase()]
  if (!list) return { status: 404, body: { error: `Unknown filter list '${q.list}'.` } }
  const [section, args] = list(q)
  return sectionRows(section, args)
})
