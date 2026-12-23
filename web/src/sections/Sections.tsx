import type { SectionRow } from '../api'
import { rollup, sum } from '../useData'
import { count, pct } from '../format'
import { BarList, Ledger, Tile } from '../components/charts'
import { C } from '../palette'
import { DataTable, type Column } from '../components/DataTable'
import { Card, Loadable } from '../components/ui'
import { DegreeCell, Quiet, SectionSkeleton } from './shared'
import { degreeKey, degreeName, usePortion, type SectionProps } from './helpers'

const columns: Column<SectionRow>[] = [
  { key: 'degree', header: 'Degree', cell: (r) => <DegreeCell row={r} />, sort: degreeName },
  { key: 'section', header: 'Section', cell: (r) => r.section ?? '–', sort: (r) => r.section ?? '' },
  { key: 'type', header: 'For', cell: (r) => (r.rowKind === 'Repeat' ? `Repeating ${r.courseCode ?? 'a course'}` : 'All courses of the batch'), sort: (r) => r.rowKind },
  { key: 'semester', header: 'Made for', cell: (r) => r.semester ?? '–', sort: (r) => r.semesterStart ?? '', nowrap: true },
  { key: 'students', header: 'Students', cell: (r) => count(r.students), sort: (r) => r.students, align: 'right' },
  { key: 'seats', header: 'Seats', cell: (r) => (r.seats === null ? 'No limit' : count(r.seats)), sort: (r) => r.seats ?? -1, align: 'right' },
  { key: 'free', header: 'Free seats', cell: (r) => (r.seats === null ? '–' : count(r.freeSeats)), sort: (r) => (r.seats === null ? -1 : r.freeSeats), align: 'right' },
]

export function Sections({ q, reload }: SectionProps) {
  const state = usePortion<SectionRow>('sections', q, reload)
  return (
    <Loadable state={state} noun="sections" skeleton={<SectionSkeleton />}>
      {(rows) => {
        const main = rows.filter((r) => r.rowKind === 'Main'), repeat = rows.filter((r) => r.rowKind === 'Repeat')
        const without = rows.filter((r) => r.rowKind === 'None')
        const seats = sum(main, (r) => r.seats ?? 0), placed = sum(main, (r) => r.students), free = sum(main, (r) => r.freeSeats)
        const unplaced = sum(without, (r) => r.students), notSplit = sum(without.filter((r) => !r.sectionsMade), (r) => r.students)
        const degrees = rollup(main, degreeKey, ['students', 'freeSeats'])
        const classes = [...main, ...repeat]
        return (
          <div className="space-y-4">
            <Ledger cols={4}>
              <Tile label="Sections" value={count(main.length)} note={repeat.length > 0 ? `and ${count(repeat.length)} repeat ${repeat.length === 1 ? 'class' : 'classes'}` : `in ${count(degrees.length)} ${degrees.length === 1 ? 'degree' : 'degrees'}`} />
              <Tile label="Students in sections" value={count(placed)} note={`${pct(placed, seats)} of ${count(seats)} seats`} />
              <Tile label="Free seats" value={count(free)} note={`${count(main.filter((r) => r.freeSeats === 0).length)} of ${count(main.length)} sections are full`} />
              <Tile label="Students without a section" value={count(unplaced)} alert={unplaced > notSplit}
                note={unplaced === 0 ? 'Everyone has a section' : notSplit > 0 ? `${count(notSplit)} in a batch not split into sections` : 'Their batch has sections'} />
            </Ledger>

            <div className="grid gap-4 xl:grid-cols-2">
              <Card title="Students and free seats by degree" subtitle="Main sections">
                {degrees.length > 0
                  ? <BarList format={count} max={10} series={[{ label: 'Students', color: C.s1 }, { label: 'Free seats', color: C.s3 }]}
                      rows={degrees.map((g) => ({ key: g.key, label: degreeName(g.first), values: [g.students, g.freeSeats], note: `${pct(g.students, g.students + g.freeSeats)} filled` }))} />
                  : <Quiet>No sections are made yet for this view.</Quiet>}
              </Card>
              <Card title="Students without a section" subtitle="Registered students, by degree">
                {without.length > 0
                  ? <BarList format={count} max={10} series={[{ label: 'Students', color: C.s2 }]}
                      rows={without.map((r, i) => ({ key: `${r.degreeId}|${i}`, label: `${degreeName(r)}, ${r.semester ?? 'no semester'}`, values: [r.students], note: r.sectionsMade ? 'Not placed yet' : 'Taught as one class' }))} />
                  : <Quiet>Every registered student has a section.</Quiet>}
              </Card>
            </div>

            {classes.length > 0 && (
              <Card title="All sections" subtitle="A section stays with its batch every semester">
                <DataTable caption="Sections" columns={columns} rows={classes} rowKey={(r, i) => r.sectionId ?? String(i)}
                  search={(r) => `${r.degree} ${r.degreeCode} ${r.section} ${r.semester} ${r.courseCode} ${r.course}`} searchLabel="Search by degree, section or course" />
              </Card>
            )}
          </div>
        )
      }}
    </Loadable>
  )
}
