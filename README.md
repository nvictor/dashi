# Dashi

Your personal dashboard.

Drop a folder to see the status and latest updates across your workflows, coaches, tasks, conversations, and opportunities. Find what needs attention at a glance.

![Dashi dashboard](docs/demo.png)

- Compact status cards with automatic refresh.
- Filter by source or type, and search by name.
- Copy prompts for coaching, running tasks, starting or resuming workflows, resuming conversations, and evaluating opportunities. Completed and abandoned workflows offer status prompts only.
- View next actions, requests for attention and blockers for work/v1 items. The Archived filter shows items with `archived_at`.
- Sort by Due to check calendar targets across profiles. Targets are Met, Due or Overdue in each item’s time zone.
- Local and read-only. No AI or account required.

Requires macOS 26.5 or later and Apple Silicon.

## Supported folders

Dashi supports only Work Format v1. Each item needs `SKILL.md` with `metadata.format` set to `work/v1`, plus `STATE.md` and `MEMORY.md`. Dashi reads YAML frontmatter using Yams.

Older manifest packages and unversioned workflows appear as issues. Dashi offers no prompts for unsupported or invalid items. Convert older work separately with `work-designer` to use it in Dashi. Ordinary agent skills are ignored.

Choose a parent folder or an individual item. Dashi groups overlapping sources by folder path. An issue indicator explains unreadable or conflicting files. Refreshing a folder never converts its contents or starts a run.
