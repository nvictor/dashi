# Dashi

Your personal dashboard.

Drop a folder to see the status and latest updates across your workflows, coaches, tasks, conversations, and opportunities. Find what needs attention at a glance.

![Dashi dashboard](docs/demo.png)

- Overview groups work into Needs Attention, Due and Other Work. Finished work stays collapsed at the bottom.
- The sidebar also opens Needs Attention, Due, In Progress, Archived and each source folder. In Progress lists active work without a cadence. Archived lists items with `archived_at`.
- Filter by profile, search by name, and sort by Most Recent, Status or Due within each section.
- Each card shows a title, one line with the attention request or next action, and its profile and state.
- Select a card to see its description, blockers, cadence, dates, progress notes, supporting files and any issues. Arrow keys move between cards, Return opens details and Escape closes them.
- Use the copy icon for the item's main prompt: coaching, running tasks, starting or resuming workflows, resuming conversations, or evaluating opportunities. Finished work offers a status prompt only. Right-click for every available prompt.
- Due uses calendar targets in each item's time zone, across all profiles.
- Cards refresh automatically when files change.
- Local and read-only. No AI or account required.

Requires macOS 26.5 or later and Apple Silicon.

## Supported folders

Dashi supports only Work Format v1. Each item needs `SKILL.md` with `metadata.format` set to `work/v1`, plus `STATE.md` and `MEMORY.md`. Dashi reads YAML frontmatter using Yams.

Older manifest packages and unversioned workflows appear as issues. Dashi offers no prompts for unsupported or invalid items. Convert older work separately with `work-designer` to use it in Dashi. Ordinary agent skills are ignored.

Choose a parent folder or an individual item. Dashi groups overlapping sources by folder path. Unreadable or conflicting items stay visible and are marked Stale, Unable to read or Has issues. Select one to see why. Refreshing a folder never converts its contents or starts a run.
