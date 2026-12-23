import type { ResultRow } from '../api'
import { rollup, sum } from '../useData'
import { count, dateLabel, pct } from '../format'
import { BarList, Ledger, SplitBar, Tile } from '../components/charts'
import { C } from '../palette'
import { DataTable, type Column } from '../components/DataTable'
import { Card, Loadable } from '../components/ui'
import { CourseCell, Quiet, SectionSkeleton } from './shared'
import { degreeName, sectionLabel, usePortion, type SectionProps } from './helpers'

const STATE: Record<ResultRow['state'], { label: string; order: number; color: string }> = {
  Waiting: { label: 'Waiting for approval', order: 0, color: C.s4 },
  'Sent back': { label: 'Sent back to the teacher', order: 1, color: C.bad },
  Draft: { label: 'Not submitted', order: 2, color: C.s5 },
  Published: { label: 'Published', order: 3, color: C.s3 },
}
const when = (r: ResultRow) => (r.state === 'Waiting' ? r.submittedTime : r.state === 'Published' ? r.publishedTime : null)

/** A cell of two lines: the main text, and a smaller one under it. */
function Two({ top, under }: { top: string; under: string | null }) {
  return <span className="block"><span className="block text-ink">{top}</span>{under && <span className="block text-xs text-ink-3">{under}</span>}</span>
}

const columns: Column<ResultRow>[] = [
  { key: 'state', header: 'Status', sort: (r) => STATE[r.state].order, nowrap: true,
    cell: (r) => <Two top={STATE[r.state].label} under={when(r) && dateLabel(when(r))} /> },
  { key: 'course', header: 'Course', cell: (r) => <CourseCell row={r} />, sort: (r) => `${r.courseCode} ${r.part}` },
  { key: 'section', header: 'Section and teacher', sort: sectionLabel, nowrap: true,
    cell: (r) => <Two top={sectionLabel(r)} under={r.teacher ?? 'No teacher'} /> },
  { key: 'degree', header: 'Degree and semester', cell: (r) => <Two top={degreeName(r)} under={r.semester} />, sort: (r) => `${degreeName(r)} ${r.semesterStart}` },
  { key: 'published', header: 'Published', cell: (r) => `${count(r.published)} of ${count(r.students)}`, sort: (r) => r.published, align: 'right' },
  { key: 'passed', header: 'Passed', cell: (r) => count(r.passed), sort: (r) => r.passed, align: 'right' },
  { key: 'failed', header: 'Failed', cell: (r) => count(r.failed), sort: (r) => r.failed, align: 'right' },
  { key: 'rate', header: 'Pass rate', cell: (r) => pct(r.passed, r.published), sort: (r) => (r.published > 0 ? r.passed / r.published : -1), align: 'right' },
]

export function Results({ q, reload }: SectionProps) {
  const state = usePortion<ResultRow>('results', q, reload)
  return (
    <Loadable state={state} noun="results" skeleton={<SectionSkeleton />}>
      {(rows) => {
        const waiting = rows.filter((r) => r.state === 'Waiting')
        const published = sum(rows, (r) => r.published), passed = sum(rows, (r) => r.passed), failed = sum(rows, (r) => r.failed)
        const courses = rollup(rows.filter((r) => r.published > 0), (r) => r.courseId, ['passed', 'failed', 'published'])
        // The courses with the most failed grades first: those are the ones to look at.
        courses.sort((a, b) => b.failed - a.failed || b.published - a.published)
        return (
          <div className="space-y-4">
            <Ledger cols={4}>
              <Tile label="Waiting for approval" value={count(waiting.length)} alert={waiting.length > 0}
                note={waiting.length > 0 ? `${count(sum(waiting, (r) => r.students))} grades students cannot see yet` : 'No submitted grades are waiting'} />
              <Tile label="Published grades" value={count(published)} note={`in ${count(rows.filter((r) => r.published > 0).length)} classes`} />
              <Tile label="Passed" value={count(passed)} note={`${pct(passed, published)} of published grades`} />
              <Tile label="Failed" value={count(failed)} note={`${pct(failed, published)} of published grades`} />
            </Ledger>

            <div className="grid gap-4 xl:grid-cols-2">
              <Card title="Passed and failed by course" subtitle="Published grades, most failed first">
                {courses.length > 0
                  ? <BarList format={count} max={5} sort={false} otherLabel="Other courses" series={[{ label: 'Passed', color: C.s3 }, { label: 'Failed', color: C.bad }]}
                      rows={courses.map((g) => ({ key: g.key, label: `${g.first.courseCode ?? ''} ${g.first.course ?? ''}`.trim(), values: [g.passed, g.failed], note: `${pct(g.passed, g.published)} passed` }))} />
                  : <Quiet>No grades are published yet in this view.</Quiet>}
              </Card>
              <Card title="Classes by status" subtitle="Theory and lab of each section counted apart">
                <SplitBar format={count} parts={(Object.keys(STATE) as ResultRow['state'][]).map((k) => ({ label: STATE[k].label, value: rows.filter((r) => r.state === k).length, color: STATE[k].color }))} />
              </Card>
            </div>

            <Card title="Results by course and section" subtitle="Classes that have grades, those waiting first">
              <DataTable caption="Results by course and section" columns={columns} rows={rows} rowKey={(r, i) => `${r.semesterId}|${r.degreeId}|${r.semesterNo}|${r.courseId}|${r.part}|${r.section}|${i}`} initialSort={{ key: 'state', dir: 'asc' }}
                search={(r) => `${r.courseCode} ${r.course} ${r.teacher} ${r.degree} ${r.degreeCode} ${sectionLabel(r)} ${r.semester} ${STATE[r.state].label}`} searchLabel="Search by course, section or teacher" />
            </Card>
          </div>
        )
      }}
    </Loadable>
  )
}
