import { useState } from 'react'
import type { TeacherRow } from '../api'
import { rollup, sum } from '../useData'
import { count, nice, pct } from '../format'
import { BarList, Ledger, Tile } from '../components/charts'
import { C } from '../palette'
import { DataTable, type Column } from '../components/DataTable'
import { Card, Loadable, Segmented } from '../components/ui'
import { CourseCell, DegreeCell, Quiet, SectionSkeleton } from './shared'
import { degreeKey, degreeName, sectionLabel, usePortion, type SectionProps } from './helpers'

const columns: Column<TeacherRow>[] = [
  { key: 'course', header: 'Course', cell: (r) => <CourseCell row={r} />, sort: (r) => `${r.courseCode} ${r.part}` },
  { key: 'section', header: 'Section', cell: sectionLabel, sort: sectionLabel, nowrap: true },
  { key: 'degree', header: 'Degree', cell: (r) => <DegreeCell row={r} />, sort: degreeName },
  { key: 'semester', header: 'Semester', cell: (r) => r.semester ?? '–', sort: (r) => r.semesterStart ?? '', nowrap: true },
  { key: 'teacher', header: 'Teacher', cell: (r) => (r.teacher ? r.teacher : <span className="font-medium text-bad-ink">No teacher</span>), sort: (r) => r.teacher ?? '' },
  { key: 'students', header: 'Students', cell: (r) => count(r.students), sort: (r) => r.students, align: 'right' },
  { key: 'plan', header: 'Course plan', cell: (r) => (r.planWeeks > 0 ? `${r.coveredWeeks} of ${r.planWeeks} weeks` : 'Not written'), sort: (r) => (r.planWeeks > 0 ? r.coveredWeeks / r.planWeeks : -1), align: 'right' },
]

type Show = 'all' | 'none' | 'taught'

export function Teachers({ q, reload }: SectionProps) {
  const state = usePortion<TeacherRow>('teachers', q, reload)
  const [show, setShow] = useState<Show>('all')
  return (
    <Loadable state={state} noun="classes" skeleton={<SectionSkeleton />}>
      {(rows) => {
        const taught = rows.filter((r) => r.teacherId), open = rows.filter((r) => !r.teacherId)
        const planned = taught.filter((r) => r.planWeeks > 0)
        const weeks = sum(planned, (r) => r.planWeeks), covered = sum(planned, (r) => r.coveredWeeks)
        const one = rows.map((r) => ({ ...r, classes: 1 }))
        const teachers = rollup(one.filter((r) => r.teacherId), (r) => r.teacherId!, ['classes', 'students', 'planWeeks', 'coveredWeeks'])
        const missing = rollup(one.filter((r) => !r.teacherId), degreeKey, ['classes'])
        const all = rollup(one, degreeKey, ['classes'])
        const shown = show === 'none' ? open : show === 'taught' ? taught : rows
        return (
          <div className="space-y-4">
            <Ledger cols={4}>
              <Tile label="Teachers with courses" value={count(teachers.length)} note={`${count(taught.length)} classes in all`} />
              <Tile label="Classes" value={count(rows.length)} note="Theory and lab of each section counted apart" />
              <Tile label="Classes without a teacher" value={count(open.length)} note={`${pct(open.length, rows.length)} of all classes`} alert={open.length > 0} />
              <Tile label="Course plans covered" value={pct(covered, weeks)} note={weeks > 0 ? `${count(covered)} of ${count(weeks)} weeks, in ${count(planned.length)} ${planned.length === 1 ? 'plan' : 'plans'}` : 'No course plan is written yet'} />
            </Ledger>

            <div className="grid gap-4 xl:grid-cols-2">
              <Card title="Classes for each teacher">
                {teachers.length > 0
                  ? <BarList format={count} max={10} series={[{ label: 'Classes', color: C.s1 }]}
                      rows={teachers.map((g) => ({ key: g.key, label: g.first.teacher ?? '–', values: [g.classes],
                        note: `${g.first.designation ? `${nice(g.first.designation)}, ` : ''}${g.planWeeks > 0 ? `${g.coveredWeeks} of ${g.planWeeks} plan weeks covered` : 'no course plan yet'}` }))} />
                  : <Quiet>No class has a teacher yet in this view.</Quiet>}
              </Card>
              <Card title="Classes without a teacher by degree">
                {missing.length > 0
                  ? <BarList format={count} max={10} series={[{ label: 'Classes', color: C.s2 }]}
                      rows={missing.map((g) => ({ key: g.key, label: degreeName(g.first), values: [g.classes], note: `of ${count(all.find((a) => a.key === g.key)?.classes ?? 0)} classes` }))} />
                  : <Quiet>Every class has a teacher.</Quiet>}
              </Card>
            </div>

            <Card title="Classes and teachers" subtitle="One row for the theory or lab of each section"
              action={<Segmented label="Classes to show" value={show} onChange={setShow} options={[['all', 'All'], ['none', 'No teacher'], ['taught', 'With teacher']] as const} />}>
              {shown.length > 0
                ? <DataTable key={show} caption="Classes and teachers" columns={columns} rows={shown} rowKey={(r, i) => `${r.semesterId}|${r.degreeId}|${r.semesterNo}|${r.courseId}|${r.part}|${r.section}|${i}`}
                    search={(r) => `${r.courseCode} ${r.course} ${r.teacher} ${r.degree} ${r.degreeCode} ${sectionLabel(r)} ${r.semester}`} searchLabel="Search by course, teacher or degree" />
                : <Quiet>{show === 'none' ? 'Every class has a teacher.' : 'No class has a teacher yet.'}</Quiet>}
            </Card>
          </div>
        )
      }}
    </Loadable>
  )
}
