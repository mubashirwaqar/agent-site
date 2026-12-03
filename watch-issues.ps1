param(
    [int]$PollIntervalSeconds = 30
)

$ErrorActionPreference = "Stop"

# Ensure tracking labels exist in the repo (silently skips if already created)
# Ensure tracking labels exist in the repo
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
            $IssueTitle = $TargetIssue.title
            $IssueBody = $TargetIssue.body
            $Branch = "opencode/issue-$IssueNum"

            Write-Host "[$(Get-Date -Format 'HH:mm:ss')] Found Issue #$IssueNum`: $IssueTitle" -ForegroundColor Green

            # Claim the issue immediately so the next loop doesn't duplicate work
            gh issue edit $IssueNum --add-label "agent-in-progress" | Out-Null
            gh issue comment $IssueNum --body "🤖 OpenCode picked up this task and is working on branch ``$Branch``..." | Out-Null

            # 1. Start clean from main on an issue-specific branch
            git checkout main
            git pull origin main
            git checkout -B $Branch

            # 2. Start local sandbox server in the background
            $ServerProcess = Start-Process -FilePath "python" -ArgumentList "-m", "http.server", "8080", "--directory", "." -PassThru -WindowStyle Hidden
            Start-Sleep -Seconds 2

            try {
                # Build prompt from the entire issue (strip the '@agent' trigger word)
                $CleanTitle = ($IssueTitle -replace "(?i)@agent", "").Trim()
                $CleanBody = ($IssueBody -replace "(?i)@agent", "").Trim()
                $FullPrompt = @"
Implement the following GitHub Issue (#$IssueNum):
Title: $CleanTitle
Details:
$CleanBody

After editing the files, open http://localhost:8080/index.html using Playwright MCP, inspect both desktop and mobile layouts, and fix any visual or functional issues.
"@
                opencode run $FullPrompt
            }
            finally {
                if ($ServerProcess -and !$ServerProcess.HasExited) {
                    Stop-Process -Id $ServerProcess.Id -Force
                }
            }

            # 3. Commit, push, and create PR linked to the issue
            $Changes = git status --porcelain
            if ([string]::IsNullOrWhiteSpace($Changes)) {
                gh issue comment $IssueNum --body "⚠️ OpenCode finished running, but no file changes were generated." | Out-Null
                gh issue edit $IssueNum --remove-label "agent-in-progress" --add-label "agent-done" | Out-Null
            }
            else {
                $ShortTitle = if ($CleanTitle.Length -gt 60) { $CleanTitle.Substring(0, 60) } else { $CleanTitle }

                git add -A
                git commit -m "feat(site): $ShortTitle (fixes #$IssueNum)"
                git push -u origin $Branch --force

                $PrUrl = gh pr create `
                    --base main `
                    --head $Branch `
                    --title "Fix #$IssueNum`: $ShortTitle" `
                    --body "Automated implementation for #$IssueNum.`n`nCloses #$IssueNum"

                # Mark issue done and post the PR link directly on the issue
                gh issue edit $IssueNum --remove-label "agent-in-progress" --add-label "agent-done" | Out-Null
                gh issue comment $IssueNum --body "✅ Pull Request created and ready for review: $PrUrl" | Out-Null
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