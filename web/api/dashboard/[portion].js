// GET /api/dashboard/{portion}: one portion through its procedure with the shared filters.
// Ints: 0 or missing = all; guids and dates: missing = all.
import { handler, sectionRows, sectionName, intParam, guidParam, dateParam } from '../_lib/db.js'

const PORTIONS = ['Summary', 'Registrations', 'Admissions', 'Collections', 'Receivables', 'Defaulters', 'Installments', 'Discounts',
  'Applications', 'Sections', 'Teachers', 'Results',
  'Employees', 'SalaryStructure', 'SalarySheet', 'Attendance']

export default handler(async (q) => {
  const section = sectionName(q.portion)
  if (!section || !PORTIONS.includes(section)) return { status: 404, body: { error: `Unknown portion '${q.portion}'.` } }
  return sectionRows(section, {
    CompanyId: intParam(q, 'companyId'),
    BranchId: intParam(q, 'branchId'),
    FacultyId: guidParam(q, 'facultyId'),
    DepartmentId: intParam(q, 'departmentId'),
    DegreeId: guidParam(q, 'degreeId'),
    SemesterId: guidParam(q, 'semesterId'),
    StartDate: dateParam(q, 'startDate'),
    EndDate: dateParam(q, 'endDate'),
  })
})
