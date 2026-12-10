# Exercise the installed Codex CLI's native instruction discovery without a model call.
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('meowsky-codex-instructions-' + [guid]::NewGuid().ToString('N'))
$oldCodexHome = $env:CODEX_HOME
$oldLocation = (Get-Location).Path

function Assert-True([bool]$condition, [string]$label) {
  if (-not $condition) { throw "$label failed" }
}

try {
  $project = Join-Path $fixture 'external-project'
  $codexHome = Join-Path $fixture 'codex-home'
  New-Item -ItemType Directory -Path $project -Force | Out-Null
  & git -C $project init --quiet
  if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the external test repository.' }
  $devKitInstructions = [IO.File]::ReadAllText((Join-Path $repo 'AGENTS.md'))
  [IO.File]::WriteAllText((Join-Path $project 'AGENTS.md'), "Project-specific instruction marker: PROJECT_RULE_4821`n`n$devKitInstructions")

  $env:CODEX_HOME = $codexHome
  $installer = Join-Path $repo 'features/codex/install-instructions.ps1'
  & $installer | Out-Null
  $globalPath = Join-Path $codexHome 'AGENTS.md'
  Assert-True (Test-Path -LiteralPath $globalPath -PathType Leaf) 'Global installation'
  $sourcePath = Join-Path $repo 'features/codex/global-instructions.md'
  Assert-True (([IO.File]::ReadAllBytes($globalPath) -join ',') -eq ([IO.File]::ReadAllBytes($sourcePath) -join ',')) 'Installed bytes match source'

  Push-Location $project
  try {
    $prompt = (& codex debug prompt-input 'instruction discovery probe' | Out-String)
    if ($LASTEXITCODE -ne 0) { throw 'codex debug prompt-input failed.' }
  } finally {
    Pop-Location
  }
  $globalIndex = $prompt.IndexOf('Meowsky global Codex instructions', [StringComparison]::Ordinal)
  $projectIndex = $prompt.IndexOf('PROJECT_RULE_4821', [StringComparison]::Ordinal)
  Assert-True ($globalIndex -ge 0) 'Global instructions discovered outside DevKit'
  Assert-True ($projectIndex -gt $globalIndex) 'Project instructions follow global instructions'
  Assert-True ($prompt.Contains('Approval covers only the prepared file list')) 'Edit gate discovered'
  Assert-True ($prompt.Contains('present a concise proposal in a normal message')) 'Readable proposal rule discovered'
  Assert-True ($prompt.Contains('Offer to expand it as')) 'File plan expansion discovered'
  Assert-True ($prompt.Contains('In every edit gate, recommend a specific model in bold and a specific reasoning effort, with a brief task-specific reason')) 'Task-specific model recommendation discovered'
  Assert-True ($prompt.Contains('without referring to the user''s current model or suggesting that they keep or switch models')) 'Recommendation independent of current model discovered'
  Assert-True ($prompt.Contains('final line, immediately before the separate approval question')) 'Final placement of model recommendation discovered'
  Assert-True ($prompt.Contains('Do not add Token value, implementer Recommendation, or Manual path fields')) 'Unwanted gate fields excluded'
  Assert-True ($prompt.Contains('Do not squeeze the proposal into a question title')) 'Short confirmation question rule discovered'
  Assert-True ($prompt.Contains('a Goal continuation never counts as approval')) 'Goal approval boundary discovered'
  Assert-True ($prompt.Contains('A mention of another repository does not authorize exploring it')) 'Repository boundary discovered'
  Assert-True ($prompt.Contains('suggest a model and reasoning effort with a brief reason')) 'Conditional model guidance discovered'
  $globalInstructions = [IO.File]::ReadAllText($globalPath)
  $projectPrompt = $prompt.Substring($projectIndex)
  Assert-True (-not $globalInstructions.Contains('## Disposable project workspace')) 'Disposable workspace guidance stays project-scoped'
  Assert-True ($projectPrompt.Contains('use the root `.meowsky/` directory')) 'Disposable project workspace guidance discovered'
  Assert-True ($projectPrompt.Contains('do not read the whole directory by default')) 'Referenced inputs remain scoped'
  Assert-True ($projectPrompt.Contains('Nothing needed to build, run, test, deploy, or understand')) 'Maintained project remains independent of workspace'
  Assert-True (-not $prompt.Contains('File size is a warning signal')) 'Detailed conventions are not preloaded'
  Assert-True (-not $prompt.Contains('Top-level project tree:')) 'Generated tree is not in global instructions'
  Assert-True (-not $prompt.Contains('Git status at startup:')) 'Git snapshot is not in global instructions'

  $custom = "Existing user instructions: DO_NOT_OVERWRITE_4821`n"
  $matchingOutput = & $installer 6>&1 | Out-String
  Assert-True ($matchingOutput.Contains('are already current')) 'Matching install reports current instructions'
  Assert-True (@(Get-ChildItem -LiteralPath $codexHome -Filter 'AGENTS.md.meowsky-backup-*').Count -eq 0) 'Matching install creates no backup'

  [IO.File]::WriteAllText($globalPath, $custom)
  $customHash = (Get-FileHash -LiteralPath $globalPath).Hash
  $shell = (Get-Process -Id $PID).Path
  '' | & $shell -NoProfile -ExecutionPolicy Bypass -File $installer | Out-Null
  Assert-True ($LASTEXITCODE -eq 0) 'Default choice completes successfully'
  Assert-True ((Get-FileHash -LiteralPath $globalPath).Hash -eq $customHash) 'Default choice keeps existing instructions'

  & $shell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $installer | Out-Null
  Assert-True ($LASTEXITCODE -eq 0) 'Unavailable input completes successfully'
  Assert-True ((Get-FileHash -LiteralPath $globalPath).Hash -eq $customHash) 'Unavailable input keeps existing instructions'
  Assert-True (@(Get-ChildItem -LiteralPath $codexHome -Filter 'AGENTS.md.meowsky-backup-*').Count -eq 0) 'Keeping an existing file creates no backup'

  $replacementOutput = 'replace' | & $shell -NoProfile -ExecutionPolicy Bypass -File $installer | Out-String
  Assert-True ($LASTEXITCODE -eq 0) 'Approved replacement completes successfully'
  $backups = @(Get-ChildItem -LiteralPath $codexHome -Filter 'AGENTS.md.meowsky-backup-*')
  Assert-True ($backups.Count -eq 1) 'Approved replacement creates one backup'
  Assert-True ($replacementOutput.Contains($backups[0].FullName)) 'Approved replacement reports the backup path'
  Assert-True ((Get-FileHash -LiteralPath $backups[0].FullName).Hash -eq $customHash) 'Backup bytes match the original'
  Assert-True ((Get-FileHash -LiteralPath $globalPath).Hash -eq (Get-FileHash -LiteralPath $sourcePath).Hash) 'Replacement bytes match the template'
  Write-Host 'PASS: global and project instruction discovery, edit gate, context separation, and confirmed replacement with backup.'
} finally {
  $env:CODEX_HOME = $oldCodexHome
  Set-Location $oldLocation
  if (Test-Path -LiteralPath $fixture) {
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\', '/')
    $target = [IO.Path]::GetFullPath($fixture)
    if (-not $target.StartsWith($tempRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
      throw "Refusing to remove a test fixture outside the temporary directory: $target"
    }
    Remove-Item -LiteralPath $target -Recurse -Force
  }
}
