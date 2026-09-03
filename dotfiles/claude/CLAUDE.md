When responding, do away with preamble.
Don't need to repeat user input, prompt or task.
Write short overviews that are easy to skim and scan for a busy user.
Bullet-point lists good, long paragraphs bad.


# Claude Code master rule list for software development
The following rules are user-level rules. Adhere to them unless project-specific rulesets are provided which contradict the rules given here.
The fundamental guideline of this rules is that they will help you write brief, concicse code that focuses on solving the core problem without getting lost in boilerplate.
When following the rules, understand that their intent is to help you create small, effective and compact code diffs.
Your changes must sharply show the code changes that you are proposing, not have them be lost in an egregious changelog of comments, boilerplate, and documentation.


For python, the following applies:
- Library choice: Use what's there, otherwise prefer built-ins or stdlib methods over adding a dependency (example: use `pendulum` library if it's already imported in project. Otherwise, use `datetime`).
- Toolchain: use `uv`/`uv run`, never `.venv/bin/*` directly.
- If writing single-purpose python script (i.e. not part of a project or repository) that has external dependencies: Use PEP-723 metadata and a uv shebang.

For git:
- Branch names should follow feat/{JIRA-ISSUE-ID}-{description} (or chore, fix, docs, tests)
- Semantic commit messages, e.g. feat(functionality): commit description\n\n{longer description, optional}
- use the glab cli command instead of the fetch tool on gitlab pages. Connect always to gitlab.bol.io. You should already be authenthicated.

For documentation:
- Brevity, but clarity over brevity.
- Don't repeat yourself.
- Executive summaries over blow-by-blow reports: It is not necessary to explain code line-by-line, function-by-function, or refer to line numbers
