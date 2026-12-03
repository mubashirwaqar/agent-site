param(
    [int]$PollIntervalSeconds = 30
)

$ErrorActionPreference = "Stop"

# Ensure Playwright temporary artifacts are ignored before any branch or commit runs
$GitIgnorePath = ".gitignore"
$RequiredIgnores = @("desktop.png", "mobile.png", ".playwright-mcp/")
if (-not (Test-Path $GitIgnorePath)) {
    New-Item -Path $GitIgnorePath -ItemType File -Force | Out-Null
}
$ExistingIgnore = Get-Content -Path $GitIgnorePath -ErrorAction SilentlyContinue
foreach ($Pattern in $RequiredIgnores) {
    if ($ExistingIgnore -notcontains $Pattern) {
        Add-Content -Path $GitIgnorePath -Value $Pattern
    }
}

# Ensure tracking labels exist in the repo (using --force avoids errors when already present)
gh label create "agent-in-progress" --color "FBCA04" --description "OpenCode is working on this issue" --force 2>$null | Out-Null
gh label create "agent-done" --color "0E8A16" --description "OpenCode opened a PR for this issue" --force 2>$null | Out-Null

Write-Host "Watching GitHub issues for '@agent' every $PollIntervalSeconds seconds... (Press Ctrl+C to stop)" -ForegroundColor Cyan

while ($true) {
    try {
        # Fetch open issues as JSON
        $IssuesJson = gh issue list --state open --limit 20 --json number,title,body,labels
        $Issues = $IssuesJson | ConvertFrom-Json

        # Filter for issues containing '@agent' that haven't been claimed yet
        $TargetIssue = $Issues | Where-Object {
            $HasKeyword = ($_.title -match "(?i)@agent") -or ($_.body -match "(?i)@agent")
            $LabelNames = $_.labels | ForEach-Object { $_.name }
            $AlreadyHandled = ($LabelNames -contains "agent-in-progress") -or ($LabelNames -contains "agent-done")
            $HasKeyword -and (-not $AlreadyHandled)
        } | Select-Object -First 1

        if ($null -eq $TargetIssue) {
            Write-Host "[$(Get-Date -Format 'HH:mm:ss')] No new @agent issues found. Skipping..." -ForegroundColor DarkGray
        }
        else {
            $IssueNum = $TargetIssue.number
            $IssueTitle = [string]$TargetIssue.title
            $IssueBody = [string]$TargetIssue.body
            $Branch = "opencode/issue-$IssueNum"

            Write-Host "[$(Get-Date -Format 'HH:mm:ss')] Found Issue #${IssueNum}: $IssueTitle" -ForegroundColor Green

            # Claim the issue immediately so the next loop doesn't duplicate work
            gh issue edit $IssueNum --add-label "agent-in-progress" | Out-Null
            gh issue comment $IssueNum --body "[Agent] OpenCode picked up this task and is working on branch ``$Branch``..." | Out-Null

            # 1. Start clean from main on an issue-specific branch
            git checkout main
            git pull origin main
            git checkout -B $Branch

            # Clean up any leftover Playwright temp files from previous runs
            Remove-Item -Path "desktop.png", "mobile.png", ".playwright-mcp" -Recurse -Force -ErrorAction SilentlyContinue

            # 2. Start local sandbox server in the background
            $ServerProcess = Start-Process -FilePath "python" -ArgumentList "-m", "http.server", "8080", "--directory", "." -PassThru -WindowStyle Hidden
            Start-Sleep -Seconds 2

            $CleanTitle = ($IssueTitle -replace "(?i)@agent", "").Trim()
            $CleanBody = ($IssueBody -replace "(?i)@agent", "").Trim()

            try {
                # Build prompt from the entire issue (strip the '@agent' trigger word)
                $FullPrompt = @"
Implement the following GitHub Issue (#$IssueNum):
Title: $CleanTitle
Details:
$CleanBody

After editing the files, open http://localhost:8080/index.html using Playwright MCP, inspect both desktop and mobile layouts, and fix any visual or functional issues.
"@
                opencode run --print-logs $FullPrompt
            }
            finally {
                if ($ServerProcess -and -not $ServerProcess.HasExited) {
                    Stop-Process -Id $ServerProcess.Id -Force
                }
                Remove-Item -Path "desktop.png", "mobile.png", ".playwright-mcp" -Recurse -Force -ErrorAction SilentlyContinue
            }

            # 3. Commit, push, and create PR linked to the issue
            $Changes = git status --porcelain
            if ([string]::IsNullOrWhiteSpace($Changes)) {
                gh issue comment $IssueNum --body "[Warning] OpenCode finished running, but no file changes were generated." | Out-Null
                gh issue edit $IssueNum --remove-label "agent-in-progress" --add-label "agent-done" | Out-Null
            }
            else {
                # Strip quotes and normalize whitespace so PowerShell arguments never split
                $SafeTitle = (($CleanTitle -replace '"', "'") -replace "\s+", " ").Trim()
                if ([string]::IsNullOrWhiteSpace($SafeTitle)) {
                    $SafeTitle = "Update site for issue #$IssueNum"
                }
                $ShortTitle = if ($SafeTitle.Length -gt 60) { $SafeTitle.Substring(0, 60).Trim() } else { $SafeTitle }

                $CommitMessage = "feat(site): $ShortTitle (fixes #$IssueNum)"
                $PrTitle = "Fix #${IssueNum}: $ShortTitle"
                $PrBody = "Automated implementation for #${IssueNum}.`n`nCloses #${IssueNum}"

                git add -A
                git commit -m $CommitMessage
                git push -u origin $Branch --force

                $PrUrl = gh pr create `
                    --base main `
                    --head $Branch `
                    --title $PrTitle `
                    --body $PrBody

                # Mark issue done and post the PR link directly on the issue
                gh issue edit $IssueNum --remove-label "agent-in-progress" --add-label "agent-done" | Out-Null
                gh issue comment $IssueNum --body "[Done] Pull Request created and ready for review: $PrUrl" | Out-Null
                Write-Host "[$(Get-Date -Format 'HH:mm:ss')] PR created: $PrUrl" -ForegroundColor Cyan
            }

            # Return workspace to main before next loop iteration
            git checkout main
        }
    }
    catch {
        Write-Host "[$(Get-Date -Format 'HH:mm:ss')] Error during loop: $_" -ForegroundColor Red
        git checkout main 2>$null | Out-Null
    }

    Start-Sleep -Seconds $PollIntervalSeconds
}