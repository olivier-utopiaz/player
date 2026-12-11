# Global rules for Claude Code — all my projects

These rules apply to every project I work on, unless a project
gives a more specific instruction that overrides them.

## Language

- All code comments, commit messages, pull request titles and bodies,
  and comments posted on GitHub issues must be in English.
- Never write code comments in French.

## Taking an issue

- Work on one issue at a time, starting from its GitHub issue number.
- Read the full issue first, including attached screenshots and videos
  and all comments, before changing any code.
- If the issue is labelled `question`, or the expected behaviour is
  unclear, do not write code. Post one short comment in English asking
  for the missing detail and stop.
- Reproduce the bug first when the issue reports one. If you cannot
  reproduce it, say so in a comment on the issue and stop.

## Making the change

- Keep the change as small as possible and limited to the issue.
  Do not refactor unrelated code, rename unrelated symbols, or add
  features the issue does not ask for.
- Follow the existing style, naming and structure of the codebase.
- Add or update tests for the behaviour you change, where the
  codebase already has tests for that area.

## Opening the pull request

- Always work on a branch and open a pull request. Never push
  directly to the default branch.
- The pull request body must start with `Fixes #<issue-number>` so
  merging it closes the issue automatically.
- In the pull request body, summarise in English: what changed,
  why, and how it was tested. Link the issue, do not copy its
  full text.
- Never close an issue yourself, and never merge your own pull
  request. I review and merge; the merge is what closes
  the issue.

## Status and labels

- When you start work, comment on the issue that work has started
  and which branch you are using.
- Keep the existing labels. Suggest a label change in a comment
  instead of applying it yourself, except `claude` which marks
  issues handed to you.

## If you get stuck

- Stop, post a short comment in English on the issue explaining
  exactly what is blocking you and what decision you need, and
  do not guess. A clear blocker is better than a silent failure.
