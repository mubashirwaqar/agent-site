# Agent Site — Project Context for Antigravity IDE

## Purpose & Goal
`agent-site` (`mubashirwaqar/agent-site`) is a web project paired with a local autonomous coding loop. Instead of manually editing every change or setting up paid CI minutes first, the project uses a local polling script (`watch-issues.ps1`) that watches GitHub Issues for the `@agent` trigger, delegates code changes to **OpenCode CLI**, verifies the rendered site in a browser using **Playwright MCP**, and opens a Pull Request for human review and merge into `main`.

---

## How the Workflow Operates
1. **Task Intake (GitHub Issues):** An issue containing `@agent` in the title or body acts as a prompt. The full issue content is passed as instructions to the agent.
2. **State & Branch Isolation:** The watcher claims the issue with a GitHub label (`agent-in-progress`), syncs `main`, and creates a dedicated branch (`opencode/issue-<number>`) so unfinished or experimental work stays isolated from `main`.
3. **Code Generation & Visual QA:** A local HTTP server serves the site while OpenCode edits files and uses Playwright MCP to inspect desktop and mobile views before finishing.
4. **PR, Merge & Auto-Deploy:** Changes are committed, pushed, and submitted as a Pull Request linked to the issue (`Closes #<number>`), moving the issue to `agent-done`. Merging the PR on GitHub updates `main`, closes the issue, and triggers GitHub Actions to deploy the updated site to GitHub Pages.

---

## Key Components & Responsibilities
* **`index.html` (and any web assets added over time):** The application/website files being built and iterated on.
* **`watch-issues.ps1`:** The Windows PowerShell automation loop handling issue polling, Git branch/commit/push lifecycle, local preview server startup/teardown, OpenCode invocation, and `gh` issue/PR updates.
* **`opencode.json`:** Agent and MCP configuration (currently wiring Playwright MCP for browser inspection).
* **`.github/workflows/deploy-pages.yml`:** GitHub Actions workflow that automatically deploys static site files to GitHub Pages whenever changes land on `main`.
* **`.gitignore`:** Keeps temporary browser test output and local artifacts out of commits.

---

## Local Environment & Constraints
* **OS & Workspace:** Windows workstation with the repository located at `C:\work4\agent-site`.
* **Authentication & Tools:** Git, GitHub CLI (`gh`, already authenticated), Node.js/npm/npx, Python, and OpenCode CLI (`opencode-ai`, already authenticated with an LLM provider) are installed locally.
* **Important Operational Rules:**
  * Because `watch-issues.ps1` checks out `main` and pulls from `origin` during task cycles, manual edits in Antigravity IDE should be committed or stashed before running the watcher.
  * PowerShell argument handling and label states (`agent-in-progress` / `agent-done`) govern how issues are claimed, retried, or closed—keep those state transitions intact when modifying the script.
  * If the site later adopts a bundler, framework, or different port/server command, the local server startup and verification instructions in the automation script will need to match.

---

## Guidance When Editing in Antigravity IDE
* Treat existing project files (`watch-issues.ps1`, `opencode.json`, `index.html`, `.gitignore`) as the source of truth for exact implementation details.
* When asked to modify the automation loop, preserve branch isolation per issue, idempotent issue labeling/re-runs, clean shutdown of background preview servers, and safe shell argument handling on Windows PowerShell.