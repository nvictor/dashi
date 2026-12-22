# Dashi

Your personal dashboard.

Drop a folder to see the status and latest updates across your workflows, projects, coaches, tasks, conversations, and opportunities. Find what needs attention at a glance.

![Dashi dashboard](docs/demo.png)

- Overview groups work into Needs Attention, Due and Other Work. Finished work stays collapsed at the bottom.
- Switch between Timeline and Cards in the toolbar. Timeline plots each item from its last activity to now, with the time left before a deadline and how long work has been overdue.
- The sidebar also opens Needs Attention, Due, In Progress, Archived and each source folder. In Progress lists active work without a cadence. Archived lists items with `archived_at`.
- Filter by profile, search by name, and sort by Most Recent, Status or Due within each section.
- Each item shows its profile symbol, a title, one line with the attention request or next action, and its state or deadline. Cards also show the last activity. Recurring work has a ring that fills as the day, week or month passes.
- Select an item to see its attention request or next action with a button to copy the main prompt, plus its description, blockers, cadence, dates, progress notes, supporting files and any issues. Arrow keys move between items, Return opens details and Escape closes them.
- Choose a font, weight and text size in Settings, or press Command-Plus and Command-Minus to change the size.
- Use a card's copy icon for the same prompt: coaching, running tasks, starting or resuming workflows and projects, resuming conversations, or evaluating opportunities. Finished work offers a status prompt only. Right-click for every available prompt.
- Due uses calendar targets in each item's time zone, across all profiles.
- Cards refresh automatically when files change.
- Local and read-only. No AI or account required.

Requires macOS 26.5 or later and Apple Silicon.

## Supported folders

Dashi supports only Work Format v1. Each item needs `SKILL.md` with `metadata.format` set to `work/v1`, plus `STATE.md` and `MEMORY.md`. Dashi reads YAML frontmatter using Yams.

Older manifest packages and unversioned workflows appear as issues. Dashi offers no prompts for unsupported or invalid items. Convert older work separately with `work-designer` to use it in Dashi. Ordinary agent skills are ignored.

Choose a parent folder or an individual item. Dashi groups overlapping sources by folder path. Unreadable or conflicting items stay visible and are marked Stale, Unable to read or Has issues. Select one to see why. Refreshing a folder never converts its contents or starts a run.
