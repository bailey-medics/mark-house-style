---
paths:
  - "frontend/src/pages/**"
---

# Page conventions

- Pages must **only use components from `components/`** (the Storybook
  catalogue). Do not place reusable UI inline in pages.
- If a page needs a component that does not exist in `components/`,
  build a new Storybook component first, following the components
  rule, `components.md`, then use it in the page.
- **Turva's existing pages are moving across one view at a time.** Until
  a view moves, it keeps Mantine's own components and `@mantine/form`. A
  page that moves takes the shared components and their `react-hook-form`
  fields. Do not restyle an existing page piecemeal on the way.
- **A safety page fetches through `@/lib/safety`**, never with a bare
  `fetch` or a path written by hand, and hands the components what it
  read. Every write passes the `head_sha` the page read, as
  `expected_head`, and a 409 (`isConflict`) means somebody saved first:
  keep the draft and say so.
- **A page never works out a risk level** (TH-008). It shows the levels
  the server sent, and a form shows the ones `previewAssessment` returns.
- **Every page names where it sits in the side bar.** The side bar
  shows the trail from a top link down to the open page, and marks only
  the open page as current: Safety files › BP@Home › Hazards › HAZ-001.
  A page beneath another calls `usePageSublink` from
  `components/navigation` with its whole trail, up to four levels below
  a top link, as a supplier item is: Safety files › BP@Home › Supplier
  documents › SRC-001 › U-001. A page that is a top link itself, such
  as Settings, needs none. A form for a record, such as editing HAZ-001,
  stops at the record's own level, which stays marked while it is
  edited; the form adds no level of its own. Test the trail, as
  `SideNav.test.tsx` does.
- **Every page is the same width, set once by `MainLayout`.** A page,
  new or old, never sets a width of its own: no `maw`, `miw` or `w`
  prop, no `Container`, and no `maxWidth`, `minWidth` or `max-width` in a
  style or stylesheet. So moving between pages never changes the width.
  A table column's `width` is the column's and is fine.
  `MainLayout.test.tsx` checks the pages folder.
- **Every box takes the theme's one corner, `md`.** Fields, cards,
  buttons and any box drawn round text, such as a value shown for a
  choice, a code block or a callout, all round their corners with
  `var(--mantine-radius-md)`, or set no radius and take it from the
  theme. So no box looks sharper than the field beside it. Only a mark
  the size of a line of text takes `xs`, and a pill or a dot is round.
  `theme.test.tsx` checks every stylesheet and every `radius` prop.
- **A page never places a message card itself.** It writes
  `PageStateMessage`, from `components/page-message`, where the
  condition is worked out, and its `FormStatus` where the form is, and
  both show directly under the page's title. Several written together go
  in one `PageOutcomes`, so they keep their order. A part whose message
  moved says a short line in its place, such as "Not available.". ESLint
  refuses `StateMessage` and `FormStatusCard` on a page. Check the place
  with `expectDirectlyBelowTitle`.
- **Right-justify all buttons** - wrap buttons in
  `<Group justify="flex-end">` so they align to the right of their
  container.
- **Never use `clearable` on SelectField** - do not add the clear (X)
  button to select inputs. If a field is optional, use placeholder text
  to indicate this.

<!-- cspell:words clearable -->
