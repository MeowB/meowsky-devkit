# Dependency-free regression checks. External programs and interactive panels are mocked.
param([string]$BaselineRevision = '3eb387f66ace380745b68ea78a3c1ce08c22de1d')
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('meowsky-tests-' + [guid]::NewGuid().ToString('N'))
$originalLocation = (Get-Location).Path
$originalLocalAppData = $env:LOCALAPPDATA
$originalWorkHome = $env:WORK_HOME
$originalDevkitHome = $env:MEOWSKY_DEVKIT_HOME
$originalPanel = $env:MEOWSKY_PANEL
$originalPath = $env:Path
$originalCompilerBin = $env:MEOWSKY_C_TOOLCHAIN_BIN
$checks = 0
function Assert-Equal($actual, $expected, [string]$label) {
  if (([string]$actual -replace "`r`n", "`n") -cne ([string]$expected -replace "`r`n", "`n")) { throw "$label failed.`nExpected: $expected`nActual: $actual" }
  $script:checks++
}
function Assert-Throws([scriptblock]$action, [string]$message) {
  $caught = $null
  try { & $action } catch { $caught = $_.Exception.Message }
  Assert-Equal $caught $message 'Expected error'
}
function Capture([scriptblock]$action) {
  return ((& $action 6>&1 | ForEach-Object { $_.ToString() }) -join "`n").TrimEnd()
}
function Remove-Ansi([string]$Text) {
  $Text -replace ([char]27 + '\[[0-9;]*m'), ''
}
try {
  New-Item -ItemType Directory -Path $fixture | Out-Null
  $env:LOCALAPPDATA = Join-Path $fixture 'config'
  $env:WORK_HOME = Join-Path $fixture 'work'
  $env:MEOWSKY_DEVKIT_HOME = $repo
  $env:MEOWSKY_PANEL = ''
  foreach ($directory in @('work', 'work/project', 'work/project/nested', 'work/project/node_modules', 'work/project/.git')) {
    New-Item -ItemType Directory -Path (Join-Path $fixture $directory) | Out-Null
  }
  Set-Content (Join-Path $fixture 'work/project/z.txt') 'z'
  Set-Content (Join-Path $fixture 'work/project/a.md') '# Preview'
  Set-Content (Join-Path $fixture 'work/project/nested/child.txt') 'child'
  Set-Content (Join-Path $fixture 'work/project/sample.pdf') 'fixture'
  foreach ($file in Get-ChildItem $repo -Recurse -Include *.ps1,*.psd1) {
    $parseErrors = $null
    [void][Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$parseErrors)
    Assert-Equal $parseErrors.Count 0 "Parse $($file.Name)"
  }
  $compilerBin = Join-Path $fixture 'compiler/bin'
  New-Item -ItemType Directory -Path $compilerBin -Force | Out-Null
  [IO.File]::WriteAllText((Join-Path $compilerBin 'gcc.exe'), '')
  [IO.File]::WriteAllText((Join-Path $compilerBin 'gdb.exe'), '')
  $env:MEOWSKY_C_TOOLCHAIN_BIN = $compilerBin
  $env:Path = "C:\Program Files\PostgreSQL\17\bin;$compilerBin;$($compilerBin.ToUpperInvariant().Replace('\', '/'));$originalPath"
  . (Join-Path $repo 'powershell/profile.ps1')
  $compilerKey = [IO.Path]::GetFullPath($compilerBin).TrimEnd('\').ToLowerInvariant()
  Assert-Equal (($env:Path -split ';')[0].ToLowerInvariant()) $compilerKey 'Profile puts selected compiler before machine PATH'
  Assert-Equal (@($env:Path -split ';' | Where-Object { $_.Replace('/', '\').TrimEnd('\').ToLowerInvariant() -eq $compilerKey }).Count) 1 'Profile deduplicates selected compiler path'
  if (Get-Module -Name PSReadLine) {
    $inputColors = Get-PSReadLineOption
    $expectedInputColors = @{
      DefaultTokenColor = 39; CommentColor = 90; KeywordColor = 92
      CommandColor = 96; StringColor = 93; NumberColor = 95; VariableColor = 97
      OperatorColor = 97; ParameterColor = 94; TypeColor = 94; MemberColor = 96; ErrorColor = 91
    }
    foreach ($name in $expectedInputColors.Keys) {
      Assert-Equal $inputColors.$name ([string][char]27 + '[' + $expectedInputColors[$name] + 'm') "PowerShell input $name follows ANSI palette"
    }
  }
  Assert-Equal $script:MeowskyCommands.Count 18 'Registered commands and aliases'
  Assert-Equal ($script:MeowskyCommands['identity'].SkipWorkRoot) $true 'Identity skips work-root dispatch'
  Assert-Equal ($script:MeowskyCommands['audit'].SkipWorkRoot) $true 'Audit skips work-root dispatch'
  Assert-Equal ($script:MeowskyCommands['.'].SkipWorkRoot) $true 'Current-directory workspace skips work-root dispatch'
  Assert-Equal (@($script:MeowskyCommands.Values | Where-Object { $_.SkipWorkRoot }).Count) 12 'Commands that skip work-root dispatch'
  Assert-Equal (@($script:MeowskyCommands.Values | Where-Object { $_.AcceptsArguments }).Count) 8 'Commands that accept extra arguments'
  foreach ($command in @('codex', 'color', 'identity', 'audit', 'review', 'refactor', 'animate', 'ptree', 'md', 'markdown', 'pdf', '.', './', 'bach', 'launchpad')) {
    $manifest = $script:MeowskyCommands[$command]
    $expectedHelp = (Get-Content -Raw (Join-Path $manifest.Directory $manifest.Help)).TrimEnd()
    Assert-Equal ((meowsky $command -h).TrimEnd()) $expectedHelp "$command -h"
    Assert-Equal ((meowsky $command -Help).TrimEnd()) $expectedHelp "$command -Help"
    Assert-Equal ((meowsky $command --help).TrimEnd()) $expectedHelp "$command --help"
  }
  $globalHelp = (Get-Content -Raw (Join-Path $repo 'core/help.txt')).TrimEnd()
  foreach ($flag in @('-h', '-Help', '-help', 'help', '--help')) {
    Assert-Equal ((Invoke-Expression "meowsky $flag").TrimEnd()) $globalHelp "Global $flag"
  }
  New-Item -ItemType Directory -Path (Join-Path $env:WORK_HOME 'dev') | Out-Null
  Set-Content -LiteralPath (Join-Path $env:WORK_HOME 'dev/keep.txt') -Value 'existing'
  meowsky
  Assert-Equal (Get-Location).Path $env:WORK_HOME 'Workspace navigation'
  foreach ($district in @('dev')) {
    Assert-Equal (Test-Path -LiteralPath (Join-Path $env:WORK_HOME $district) -PathType Container) $true "$district directory exists"
    Assert-Equal (Test-Path -LiteralPath (Join-Path $env:WORK_HOME "$district/.git")) $false "$district Git repository not initialized"
    Assert-Equal (Test-Path -LiteralPath (Join-Path $env:WORK_HOME "$district/current.md")) $false "$district personal state not created"
  }
  foreach ($projectName in @('bach', 'launchpad')) {
    Assert-Equal (Test-Path -LiteralPath (Join-Path $env:WORK_HOME $projectName)) $false "$projectName repository is not created by workspace navigation"
  }
  Assert-Equal (Test-Path -LiteralPath (Join-Path $env:WORK_HOME '.git')) $false 'Workspace Git repository not initialized'
  Assert-Equal (Test-Path -LiteralPath (Join-Path $env:WORK_HOME 'AGENTS.md')) $false 'Workspace instructions not invented'
  meowsky dev
  Assert-Equal (Get-Location).Path (Join-Path $env:WORK_HOME 'dev') 'Dev district navigation'
  meowsky
  Assert-Equal (Get-Content -Raw -LiteralPath (Join-Path $env:WORK_HOME 'dev/keep.txt')) "existing`r`n" 'Existing district content preserved on repeat'
  $conflictRoot = Join-Path $fixture 'conflict-work'
  New-Item -ItemType Directory -Path $conflictRoot | Out-Null
  Set-Content -LiteralPath (Join-Path $conflictRoot 'bach') -Value 'original'
  $env:WORK_HOME = $conflictRoot
  meowsky
  Assert-Equal (Get-Location).Path $conflictRoot 'Workspace navigation ignores unrelated project conflict'
  Assert-Equal (Get-Content -Raw -LiteralPath (Join-Path $conflictRoot 'bach')) "original`r`n" 'Conflicting file preserved'
  Assert-Equal (Test-Path -LiteralPath (Join-Path $conflictRoot 'dev')) $true 'Workspace creates dev despite unrelated project conflict'
  Assert-Equal (Test-Path -LiteralPath (Join-Path $conflictRoot 'launchpad')) $false 'No unrelated project setup on conflict'
  $fileRoot = Join-Path $fixture 'file-work'
  Set-Content -LiteralPath $fileRoot -Value 'original'
  $env:WORK_HOME = $fileRoot
  Assert-Throws { meowsky dev } "Expected a directory but found a file: $fileRoot"
  Assert-Equal (Get-Content -Raw -LiteralPath $fileRoot) "original`r`n" 'Conflicting workspace file preserved'
  $env:WORK_HOME = ''
  Assert-Equal (Get-MeowskyWorkHomePath) 'C:\meowsky' 'Default Windows workspace'
  $expectedDefaultRoot = if (Test-Path -LiteralPath 'C:\meowsky' -PathType Container) { (Resolve-Path -LiteralPath 'C:\meowsky').Path }
  Assert-Equal (Get-WorkRoot -ExistingOnly) $expectedDefaultRoot 'Completion resolves existing default workspace'
  $env:WORK_HOME = 'relative-work'
  Assert-Throws { meowsky } 'WORK_HOME must be an absolute path.'
  $env:WORK_HOME = 'F:relative-work'
  Assert-Throws { meowsky } 'WORK_HOME must be an absolute path.'
  $env:WORK_HOME = '\relative-work'
  Assert-Throws { meowsky } 'WORK_HOME must be an absolute path.'
  $env:WORK_HOME = Join-Path $fixture 'work'
  meowsky project
  $project = (Get-Location).Path
  Assert-Equal $project (Join-Path $env:WORK_HOME 'project') 'Project navigation'
  $projectWorkspace = Join-Path $project '.meowsky'
  $projectIgnore = Join-Path $project '.gitignore'
  Assert-Equal (Test-Path -LiteralPath $projectWorkspace -PathType Container) $true 'Project navigation creates disposable workspace'
  Assert-Equal ((Get-Content -Raw -LiteralPath $projectIgnore).Trim()) '/.meowsky/' 'Project navigation creates root ignore rule'
  Set-Content -LiteralPath (Join-Path $projectWorkspace 'user-input.txt') -Value 'preserve this input'
  $ignoreHash = (Get-FileHash -LiteralPath $projectIgnore -Algorithm SHA256).Hash
  $null = Ensure-MeowskyProjectWorkspace -Path $project
  Assert-Equal (Get-FileHash -LiteralPath $projectIgnore -Algorithm SHA256).Hash $ignoreHash 'Repeated project open does not duplicate ignore rule'
  Assert-Equal (Get-Content -Raw -LiteralPath (Join-Path $projectWorkspace 'user-input.txt')) "preserve this input`r`n" 'Repeated project open preserves user input'

  $gitProject = Join-Path $fixture 'tracked project'
  New-Item -ItemType Directory -Path (Join-Path $gitProject 'src') -Force | Out-Null
  & git -C $gitProject init --quiet
  Assert-Equal $LASTEXITCODE 0 'Git fixture initializes'
  Set-Content -LiteralPath (Join-Path $gitProject 'README.md') -Value '# Maintained project'
  Set-Content -LiteralPath (Join-Path $gitProject 'src/main.ps1') -Value 'Write-Output ready'
  $readmeHash = (Get-FileHash -LiteralPath (Join-Path $gitProject 'README.md') -Algorithm SHA256).Hash
  $runBeforeDeletion = (& (Join-Path $gitProject 'src/main.ps1')) -join "`n"
  $null = Ensure-MeowskyProjectWorkspace -Path (Join-Path $gitProject 'src')
  Assert-Equal (Test-Path -LiteralPath (Join-Path $gitProject '.meowsky') -PathType Container) $true 'Nested open uses Git root'
  Assert-Equal (Test-Path -LiteralPath (Join-Path $gitProject 'src/.meowsky')) $false 'Nested open creates no nested workspace'
  Set-Content -LiteralPath (Join-Path $gitProject '.meowsky/reference.txt') -Value 'referenced input'
  & git -C $gitProject check-ignore --quiet .meowsky/reference.txt
  Assert-Equal $LASTEXITCODE 0 'Git ignores project workspace contents'
  Assert-Equal (Get-Content -Raw -LiteralPath (Join-Path $gitProject '.meowsky/reference.txt')) "referenced input`r`n" 'Explicitly referenced ignored file remains readable'
  Remove-Item -LiteralPath (Join-Path $gitProject '.meowsky') -Recurse
  Assert-Equal (Get-FileHash -LiteralPath (Join-Path $gitProject 'README.md') -Algorithm SHA256).Hash $readmeHash 'Deleting workspace preserves maintained project'
  Assert-Equal ((& (Join-Path $gitProject 'src/main.ps1')) -join "`n") $runBeforeDeletion 'Maintained project still runs after workspace deletion'
  $null = Ensure-MeowskyProjectWorkspace -Path $gitProject
  Assert-Equal (Test-Path -LiteralPath (Join-Path $gitProject '.meowsky') -PathType Container) $true 'Next open recreates deleted workspace'
  Assert-Equal ((Get-Content -Raw -LiteralPath (Join-Path $gitProject '.gitignore') | Select-String -Pattern '/.meowsky/' -AllMatches).Matches.Count) 1 'Reopen does not duplicate Git ignore rule'

  $existingRuleProject = Join-Path $fixture 'existing ignore rule'
  New-Item -ItemType Directory -Path $existingRuleProject | Out-Null
  $existingRulePath = Join-Path $existingRuleProject '.gitignore'
  [IO.File]::WriteAllText($existingRulePath, "node_modules/`n.meowsky/`n", [Text.UTF8Encoding]::new($false))
  $existingRuleHash = (Get-FileHash -LiteralPath $existingRulePath -Algorithm SHA256).Hash
  $null = Ensure-MeowskyProjectWorkspace -Path $existingRuleProject
  Assert-Equal (Get-FileHash -LiteralPath $existingRulePath -Algorithm SHA256).Hash $existingRuleHash 'Equivalent existing ignore rule is preserved'

  $appendRuleProject = Join-Path $fixture 'append ignore rule'
  New-Item -ItemType Directory -Path $appendRuleProject | Out-Null
  [IO.File]::WriteAllText((Join-Path $appendRuleProject '.gitignore'), 'node_modules/', [Text.UTF8Encoding]::new($false))
  $null = Ensure-MeowskyProjectWorkspace -Path $appendRuleProject
  Assert-Equal ((Get-Content -Raw -LiteralPath (Join-Path $appendRuleProject '.gitignore')).Replace("`r`n", "`n")) "node_modules/`n/.meowsky/`n" 'New ignore rule preserves existing rule without final newline'

  $blockedProject = Join-Path $fixture 'blocked workspace'
  New-Item -ItemType Directory -Path $blockedProject | Out-Null
  Set-Content -LiteralPath (Join-Path $blockedProject '.meowsky') -Value 'user file'
  Assert-Throws { $null = Ensure-MeowskyProjectWorkspace -Path $blockedProject } "Project workspace must be a regular directory: $blockedProject\.meowsky"
  Assert-Equal (Get-Content -Raw -LiteralPath (Join-Path $blockedProject '.meowsky')) "user file`r`n" 'Conflicting user file remains intact'
  Assert-Equal (Test-Path -LiteralPath (Join-Path $blockedProject '.gitignore')) $false 'Conflict creates no ignore file'

  Assert-Equal (Resolve-MeowskyPath 'project/a.md' $env:WORK_HOME) (Join-Path $project 'a.md') 'Work-root path fallback'
  Assert-Throws { meowsky missing-project } 'Path was not found: missing-project'
  foreach ($level in @('0', '-1', 'abc')) {
    Assert-Throws { meowsky ptree $level } 'Usage: meowsky ptree [positive-level]'
  }
  # Compare tree output with the pre-refactor implementation from the user's Git HEAD.
  $baseline = (& git -C $repo show "${BaselineRevision}:powershell/profile.ps1") -join "`n"
  $baselineAst = [Management.Automation.Language.Parser]::ParseInput($baseline, [ref]$null, [ref]$null)
  $oldHelp = $baselineAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Show-MeowskyHelp' }, $true).Extent.Text
  $legacyHelp = ($globalHelp -split "`r?`n" | Where-Object { $_ -notmatch '^\s+meowsky (identity|audit|review|refactor|test)\b' }) -join "`n"
  $expectedLegacyHelp = ((& { . ([scriptblock]::Create($oldHelp)); Show-MeowskyHelp }).TrimEnd()) -replace "`r`n", "`n"
  $filter = { $_ -notmatch '^\s+meowsky color|^\s+meowsky (dev|bach|launchpad|matrix|animate)|^\s+meowsky\s+(Change to the work root|Ensure the workspace)|^\s+The work root is|^\s+otherwise \$HOME\\work|^\s+then under the work root|^\s+WORK_HOME must|^\s+Bare meowsky|^\s+dev/, bach/, and launchpad/|^\s+directories; files at those paths|^\s+commands check their own repositories|^\s+File and Codex paths|^\s+meowsky \. and ./ use|^\s+current directory with Codex,|^\s+active identity theme|^\s+dev\s+Compatibility alias|AUDIT.md, and state.json|^\s+(?:meowsky )?:C(Build|Run)\b|^\s+(Build main\.c|Build, then run|Same terminal (build|run))' }
  Assert-Equal (($legacyHelp -split "`n" | Where-Object $filter) -join "`n") (($expectedLegacyHelp -split "`n" | Where-Object $filter) -join "`n") 'Global help preserved except retired colors, Identity, and Audit'
  Assert-Equal ($globalHelp -match '(?m)^\s+dev\s+Compatibility alias') $false 'Removed standalone dev alias absent from help'
  $oldTree = $baselineAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'ptree' }, $true).Extent.Text
  foreach ($level in @(1, 2, 3, 15)) {
    $expected = Capture { . ([scriptblock]::Create($oldTree)); ptree $level }
    Assert-Equal (Remove-Ansi (Capture { ptree $level })) $expected "Tree depth $level"
    Assert-Equal (Remove-Ansi (Capture { meowsky ptree $level })) $expected "Dispatch tree depth $level"
  }
  Assert-Equal (Capture { meowsky PTREE }) (Capture { ptree }) 'Case-insensitive command'
  for ($i = 0; $i -lt 55; $i++) { Set-Content (Join-Path $project "item-$i.txt") 'item' }
  Assert-Equal (Remove-Ansi (Capture { ptree 2 })) (Capture { . ([scriptblock]::Create($oldTree)); ptree 2 }) 'Tree 50-item limit'
  $oldSnapshot = $baselineAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-MeowskyPromptTree' }, $true).Extent.Text
  Assert-Equal (Get-MeowskyPromptTree $project) (& { . ([scriptblock]::Create($oldSnapshot)); Get-MeowskyPromptTree $project }) 'Codex snapshot output'
  $env:MEOWSKY_DEVKIT_HOME = ''
  $fallbackPrompt = Get-MeowskyCodexPrompt '2026-09-26' $project 'tree fixture' 'git fixture'
  Assert-Equal ($fallbackPrompt -match [regex]::Escape("Workspace root: $project")) $true 'Fallback workspace context'
  Assert-Equal ($fallbackPrompt -match 'Today: 2026-09-26') $true 'Fallback date context'
  Assert-Equal ($fallbackPrompt -match 'tree fixture') $true 'Fallback tree context'
  Assert-Equal ($fallbackPrompt -match 'git fixture') $true 'Fallback Git context'
  $cDevelopmentGuide = Join-Path $repo 'docs/c-development.md'
  Assert-Equal ($fallbackPrompt.Contains($cDevelopmentGuide)) $true 'Fallback C guide path'
  Assert-Equal ($fallbackPrompt.Contains('$cDevelopmentGuide')) $false 'Fallback C guide placeholder resolved'
  Assert-Equal ($fallbackPrompt -match 'Before modifying any files|Never run `git commit`') $false 'Fallback excludes global rules'
  $env:MEOWSKY_DEVKIT_HOME = $repo
  $primaryPrompt = Get-MeowskyCodexPrompt '2026-09-26' $project 'tree fixture' 'git fixture'
  Assert-Equal ($primaryPrompt.Contains($cDevelopmentGuide)) $true 'Primary C guide path'
  Assert-Equal ($primaryPrompt.Contains('$cDevelopmentGuide')) $false 'Primary C guide placeholder resolved'
  Assert-Equal ($primaryPrompt -match 'Before modifying any files|Never run `git commit`') $false 'Primary excludes global rules'
  foreach ($name in @('Resolve-MeowskyCodexCommand')) {
    $oldFunction = $baselineAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name }, $true).Extent.Text
    Assert-Equal ((Get-Command $name).ScriptBlock.ToString().Trim()) (([scriptblock]::Create($oldFunction)).Ast.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $true).Body.ToString().Trim('{}').Trim()) "Preserved $name implementation"
  }
  if (Get-Command node.exe -ErrorAction SilentlyContinue) {
    $mockCodexEntry = Join-Path $fixture 'codex-argv-mock.js'
    [IO.File]::WriteAllText($mockCodexEntry, 'console.log(JSON.stringify(process.argv.slice(2)))')
    $launchPrompt = New-MeowskyCodexPromptFile -Prompt 'review fixture prompt'
    $launcher = New-MeowskyCodexNodeLauncher
    $launchedArgs = (& node.exe $launcher $mockCodexEntry $project $launchPrompt --sandbox read-only | ConvertFrom-Json)
    Assert-Equal (($launchedArgs -join '|')) "--sandbox|read-only|-C|$project|review fixture prompt" 'Codex launcher forwards review options and prompt'
    Assert-Equal (Test-Path -LiteralPath $launchPrompt) $false 'Codex launcher removes temporary prompt'
  }
  $completion = [Management.Automation.CommandCompletion]::CompleteInput('meowsky co', 10, $null)
  Assert-Equal (($completion.CompletionMatches.CompletionText | Sort-Object) -join ',') 'codex,color' 'Command completion'
  # A pre-existing project override must neither be read nor rewritten.
  $legacyDirectory = Join-Path $env:LOCALAPPDATA 'Meowsky'
  New-Item -ItemType Directory -Path $legacyDirectory -Force | Out-Null
  $legacyPath = Join-Path $legacyDirectory 'project-colors.json'
  [IO.File]::WriteAllText($legacyPath, '{"legacy":"green"}')
  $legacyBytes = [Convert]::ToBase64String([IO.File]::ReadAllBytes($legacyPath))
  $script:themeResets = 0
  function Reset-MeowskyTerminalColors { $script:themeResets++ }
  foreach ($argument in @('', 'teal', 'reset', 'default')) {
    Assert-Equal ((Capture { meowsky color $argument }) -match 'overrides are retired') $true 'Retired color command explains theme ownership'
  }
  Assert-Equal $script:themeResets 0 'Color compatibility command changes no console colors'
  Assert-Equal ([Convert]::ToBase64String([IO.File]::ReadAllBytes($legacyPath))) $legacyBytes 'Legacy colors remain untouched'
  foreach ($file in @('features/codex/codex.ps1', 'features/workspace/workspace.ps1', 'features/tree/tree.ps1', 'features/animate/matrix.ps1', 'features/animate/cat.ps1')) {
    Assert-Equal ((Get-Content -Raw (Join-Path $repo $file)) -match 'ForegroundColor|Apply-MeowskyConsoleColor|Get-MeowskyProjectConsoleColor|Apply-MeowskyProjectColor') $false "No palette override in $file"
  }

  # Mock process boundaries, exercising feature dispatch and generated arguments.
  function Get-Command {
    param([string]$Name, $CommandType, $ErrorAction)
    if ($Name -eq 'pandoc.exe') { return [pscustomobject]@{ Source = 'Invoke-TestPandoc' } }
    if ($Name -eq 'wt.exe') { return [pscustomobject]@{ Source = 'Invoke-TestWt' } }
    Microsoft.PowerShell.Core\Get-Command @PSBoundParameters
  }
  function Invoke-TestPandoc {
    $script:pandocArgs = $args
    $script:previewInputs += $args[-1]
    $global:LASTEXITCODE = 0
  }
  function Start-Process {
    param($FilePath)
    $script:opened = $FilePath
    $script:previewOutputs += $FilePath
  }
  function Invoke-TestWt { $script:terminalArgs = $args }
  function Clear-Host {}
  function Start-Sleep { param($Milliseconds) }
  function Start-MeowskyMatrix { $script:matrixStarted = $true }
  function Start-MeowskyCat { $script:catStarted = $true }
  Assert-Throws { meowsky md } 'Usage: meowsky md <file.md>'
  Assert-Throws { meowsky pdf } 'Usage: meowsky pdf <file.pdf>'
  meowsky md a.md
  Assert-Equal $script:pandocArgs[-1] (Join-Path $project 'a.md') 'Pandoc input'
  Assert-Equal ($script:pandocArgs[0..5] -join ',') '--standalone,--from,gfm,--metadata,title=Preview,--output' 'Pandoc flags'
  Assert-Equal ([IO.Path]::GetFileName($script:opened)) 'a.html' 'Markdown preview path'
  meowsky markdown a.md
  meowsky pdf sample.pdf
  Assert-Equal $script:opened (Join-Path $project 'sample.pdf') 'PDF viewer'
  Set-Content -LiteralPath (Join-Path $project 'same name.md') '# Preview'
  Set-Content -LiteralPath (Join-Path $project 'same_name.md') '# Preview'
  Set-Content -LiteralPath (Join-Path $project 'second file.pdf') 'fixture'
  New-Item -ItemType Directory -Path (Join-Path $project 'folder.md'), (Join-Path $project 'folder.pdf') | Out-Null
  Push-Location $project
  try {
    foreach ($pattern in @('*', '*.md')) {
      $script:previewInputs = @()
      $script:previewOutputs = @()
      meowsky md $pattern
      $names = $script:previewInputs | ForEach-Object { [IO.Path]::GetFileName($_) }
      Assert-Equal (($names | Sort-Object) -join '|') 'a.md|same name.md|same_name.md' "Markdown files for $pattern"
      Assert-Equal @($script:previewOutputs | Sort-Object -Unique).Count 3 "Distinct Markdown output paths for $pattern"
    }
    foreach ($pattern in @('*', '*.pdf')) {
      $script:previewOutputs = @()
      meowsky pdf $pattern
      $names = $script:previewOutputs | ForEach-Object { [IO.Path]::GetFileName($_) }
      Assert-Equal (($names | Sort-Object) -join '|') 'sample.pdf|second file.pdf' "PDF files for $pattern"
    }
    Push-Location 'folder.md'
    try {
      Set-Content -LiteralPath 'only.txt' 'fixture'
      Assert-Throws { meowsky md * } 'No .md files matched: *'
      Assert-Throws { meowsky pdf *.pdf } 'No .pdf files matched: *.pdf'
    } finally {
      Pop-Location
    }
  } finally {
    Pop-Location
  }
  meowsky animate matrix
  Assert-Equal $script:matrixStarted $true 'Matrix dispatch'
  meowsky animate cat
  Assert-Equal $script:catStarted $true 'Cat dispatch'
  Assert-Throws { meowsky animate } 'Usage: meowsky animate matrix|cat'
  Assert-Throws { meowsky animate dog } 'Usage: meowsky animate matrix|cat'
  Assert-Throws { meowsky animate cat extra } 'Usage: meowsky animate matrix|cat'
  function Resolve-MeowskyCodexCommand { return $null }
  Assert-Throws { meowsky codex } 'codex was not found. Install the Codex CLI before using meowsky codex.'
  function Resolve-MeowskyCodexCommand { 'Invoke-TestCodex' }
  function Invoke-TestCodex { $script:codexArgs = $args }
  function Get-MeowskyGitSummary { param([string]$Root) 'Git fixture' }
  # Force the original fallback branch; no installed npm shim is used.
  $script:fixturePwsh = 'C:\Program Files\PowerShell\7\pwsh.exe'
  function Get-Command {
    param([string]$Name, $CommandType, $ErrorAction)
    if ($Name -eq 'codex') { return $null }
    if ($Name -eq 'pwsh.exe') {
      if ($script:fixturePwsh) { return [pscustomobject]@{ Source = $script:fixturePwsh } }
      return
    }
    if ($Name -eq 'wt.exe') { return [pscustomobject]@{ Source = 'Invoke-TestWt' } }
    Microsoft.PowerShell.Core\Get-Command @PSBoundParameters
  }
  meowsky codex
  Assert-Equal $script:codexArgs[0] '-C' 'Codex working-directory flag'
  Assert-Equal $script:codexArgs[1] $project 'Codex default directory'
  Assert-Equal ($script:codexArgs[2] -match [regex]::Escape("Workspace root: $project")) $true 'Codex orientation substitution'
  Assert-Equal $script:themeResets 1 'Codex restores terminal theme defaults'
  meowsky codex $env:WORK_HOME
  Assert-Equal $script:codexArgs[1] $env:WORK_HOME 'Codex explicit directory'
  $pwshPath = $script:fixturePwsh
  $script:fixturePwsh = $null
  Assert-Throws { meowsky ./ } 'PowerShell 7 (pwsh.exe) was not found. Install PowerShell 7 and make it available on PATH.'
  Assert-Equal $script:terminalArgs.Count 0 'Missing PowerShell 7 does not launch Terminal'
  $script:fixturePwsh = $pwshPath
  meowsky ./
  Assert-Equal ($script:terminalArgs[0..2] -join ',') '--fullscreen,-w,-1' 'Terminal startup flags'
  $encoded = @()
  for ($i = 0; $i -lt $script:terminalArgs.Count; $i++) {
    if ($script:terminalArgs[$i] -eq '-EncodedCommand') {
      Assert-Equal $script:terminalArgs[$i-3] $pwshPath 'Each pane uses the resolved PowerShell 7 executable'
      $decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($script:terminalArgs[$i+1]))
      $encoded += $decoded
      $errors = $null
      [void][Management.Automation.Language.Parser]::ParseInput($decoded, [ref]$null, [ref]$errors)
      Assert-Equal $errors.Count 0 'Generated pane script syntax'
    }
  }
  Assert-Equal $encoded.Count 3 'Three development panes'
  Assert-Equal ($encoded[0] -match 'project_doc_max_bytes') $false 'Default workspace retains project instructions'
  foreach ($pane in $encoded) {
    Assert-Equal ($pane -match 'Reset-MeowskyTerminalColors') $true 'Every pane restores terminal theme defaults'
    Assert-Equal ($pane -match 'Apply-MeowskyConsoleColor|Apply-MeowskyProjectColor') $false 'No generated pane color override'
  }
  Assert-Equal ($encoded[1] -match 'meowsky animate matrix') $true 'Matrix pane preserved'
  Assert-Equal ($encoded[2] -match 'Start-MeowskyStatusPanel') $true 'Status pane preserved'
  Assert-Equal (($encoded -join "`n") -match 'Start-MeowskyTreePanel') $false 'No tree pane in development layout'
  $titleOverride = " -Arguments @('-c', 'tui.terminal_title=[]')"
  Assert-Equal ($encoded[0].Contains($titleOverride)) $true 'Development disables Codex title updates'
  $developmentPanes = $encoded
  $developmentArgs = @($script:terminalArgs)
  for ($i = 0; $i -lt $developmentArgs.Count; $i++) {
    if ($developmentArgs[$i] -eq '-d') { $developmentArgs[$i + 1] = '<root>' }
    if ($developmentArgs[$i] -eq '-EncodedCommand') { $developmentArgs[$i + 1] = '<script>' }
  }
  Assert-Equal (@($script:terminalArgs | Where-Object { $_ -eq 'new-tab' }).Count) 1 'Development single tab'
  Assert-Equal (@($script:terminalArgs | Where-Object { $_ -eq 'split-pane' }).Count) 2 'Development two splits'
  Assert-Equal (@($script:terminalArgs | Where-Object { $_ -eq '--suppressApplicationTitle' }).Count) 3 'Development keeps the title when pane focus changes'
  Assert-Equal (($developmentArgs -join ',') -match 'split-pane,-V,--size,0\.60') $true 'Development Codex occupies 40 percent'
  Assert-Equal (($developmentArgs -join ',') -match 'split-pane,-H,--size,0\.22') $true 'Development status split preserved'
  Assert-Equal (($developmentArgs -join ',') -match 'move-focus,up,;,move-focus,left$') $true 'Development initial focus returns to Codex'
  for ($i = 0; $i -lt $script:terminalArgs.Count; $i++) {
    if ($script:terminalArgs[$i] -eq '-d') {
      Assert-Equal $script:terminalArgs[$i + 1] $project 'Development pane directory'
    }
  }
  $promptPathEncoded = [regex]::Match($encoded[0], "FromBase64String\('([^']+)'\)").Groups[1].Value
  $promptPath = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($promptPathEncoded))
  $workspacePrompt = Get-Content -Raw -LiteralPath $promptPath
  foreach ($prompt in @($workspacePrompt, $primaryPrompt, $fallbackPrompt)) {
    Assert-Equal ($prompt -match 'dev/current\.md, dev/spec\.md, and dev/goal\.md') $true 'Startup checks development files in order'
    Assert-Equal ($prompt -match 'If none exists in dev/, check .* in development/\. .* read the files that exist') $true 'Startup supports alternate folder and partial files'
    Assert-Equal ($prompt -match 'If neither directory contains any of these files, inspect README\.md') $true 'Startup uses docs only when development files are absent'
  }
  Assert-Equal ($workspacePrompt.Contains($cDevelopmentGuide)) $true 'Current-directory workspace can locate C guide'
  Assert-Equal ([regex]::Matches($workspacePrompt, 'Workspace root:').Count) 1 'Development context appears once'
  Remove-Item -LiteralPath $promptPath
  $spacedProject = Join-Path $fixture 'project with spaces'
  New-Item -ItemType Directory -Path $spacedProject | Out-Null
  Push-Location $spacedProject
  try {
    meowsky ./
    $paneTitles = for ($i = 0; $i -lt $script:terminalArgs.Count; $i++) {
      if ($script:terminalArgs[$i] -eq '--title') { $script:terminalArgs[$i + 1] }
    }
    Assert-Equal ($paneTitles -join '|') 'project with spaces|project with spaces|project with spaces' 'Each development pane uses the same folder name with spaces'
  } finally {
    Pop-Location
  }
  foreach ($flag in @('-s', '--skip')) {
    Invoke-Expression "meowsky ./ $flag"
    $commandIndex = [array]::IndexOf($script:terminalArgs, '-EncodedCommand')
    $skipPane = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($script:terminalArgs[$commandIndex + 1]))
    Assert-Equal ($skipPane.Contains("-Arguments @('-c', 'tui.terminal_title=[]', '-c', 'project_doc_max_bytes=0')")) $true "$flag passes both Codex overrides"
  }
  Assert-Throws { meowsky bach unexpected } 'Usage: meowsky bach'
  Assert-Throws { meowsky launchpad unexpected } 'Usage: meowsky launchpad'
  $env:WORK_HOME = $conflictRoot
  Assert-Throws { meowsky bach } "Expected a directory but found a file: $conflictRoot\bach"
  Assert-Equal (Get-Content -Raw -LiteralPath (Join-Path $conflictRoot 'bach')) "original`r`n" 'Bachelor conflicting file preserved'
  Assert-Equal (Test-Path -LiteralPath (Join-Path $conflictRoot 'dev')) $true 'Bachelor conflict leaves the existing dev directory alone'
  $launchpadConflictRoot = Join-Path $fixture 'launchpad-conflict-work'
  New-Item -ItemType Directory -Path $launchpadConflictRoot | Out-Null
  Set-Content -LiteralPath (Join-Path $launchpadConflictRoot 'launchpad') -Value 'original'
  $env:WORK_HOME = $launchpadConflictRoot
  Assert-Throws { meowsky launchpad } "Expected a directory but found a file: $launchpadConflictRoot\launchpad"
  Assert-Equal (Get-Content -Raw -LiteralPath (Join-Path $launchpadConflictRoot 'launchpad')) "original`r`n" 'Launchpad conflicting file preserved'
  Assert-Equal (Test-Path -LiteralPath (Join-Path $launchpadConflictRoot 'dev')) $false 'Launchpad conflict creates no directories'
  $env:WORK_HOME = Join-Path $fixture 'work'
  $bachRoot = Join-Path $env:WORK_HOME 'bach'
  $launchpadRoot = Join-Path $env:WORK_HOME 'launchpad'
  $missingBach = Capture { meowsky bach }
  Assert-Equal ($missingBach -match 'git clone https://github.com/MeowB/bach\.git') $true 'Missing Bachelor shows its clone command'
  Assert-Equal (Test-Path -LiteralPath $bachRoot) $false 'Missing Bachelor is not replaced with an empty folder'
  Assert-Equal (Test-Path -LiteralPath $launchpadRoot) $false 'Bachelor does not create Launchpad'
  $missingLaunchpad = Capture { meowsky launchpad }
  Assert-Equal ($missingLaunchpad -match 'git clone https://github.com/MeowB/launchpad\.git') $true 'Missing Launchpad shows its clone command'
  Assert-Equal (Test-Path -LiteralPath $launchpadRoot) $false 'Missing Launchpad is not replaced with an empty folder'
  New-Item -ItemType Directory -Path $bachRoot, $launchpadRoot | Out-Null
  $script:gitScenario = 'current'
  $script:gitCalls = @()
  function git {
    $commandLine = $args -join ' '
    $script:gitCalls += $commandLine
    $global:LASTEXITCODE = 0
    if ($commandLine -match 'rev-parse --show-toplevel$') {
      if ($script:gitScenario -eq 'nonrepo') { $global:LASTEXITCODE = 1; return }
      return $args[1]
    }
    if ($commandLine -match 'remote get-url origin$') {
      if ($script:gitScenario -eq 'wrong-origin') { return 'https://github.com/MeowB/launchpad.git' }
      return 'git@github.com:MeowB/bach.git'
    }
    if ($commandLine -match 'symbolic-ref --quiet HEAD$') { return 'refs/heads/main' }
    if ($commandLine -match 'for-each-ref ') { return 'origin refs/heads/main refs/remotes/origin/main' }
    if ($commandLine -match 'fetch --quiet origin \+refs/heads/main:refs/remotes/origin/main$') {
      if ($script:gitScenario -eq 'offline') { $global:LASTEXITCODE = 1 }
      return
    }
    if ($commandLine -match 'rev-list --left-right --count') {
      if ($script:gitScenario -eq 'behind') { return '0 2' }
      if ($script:gitScenario -eq 'diverged') { return '1 2' }
      return '0 0'
    }
    throw "Unexpected Git command: $commandLine"
  }
  $expectedBachUrl = 'https://github.com/MeowB/bach.git'
  $script:gitScenario = 'nonrepo'
  $nonrepoMessage = (Test-MeowskyDistrictRepository -Root $bachRoot -RepositoryUrl $expectedBachUrl 6>&1 | Out-String)
  Assert-Equal ($nonrepoMessage -match 'not its own Git checkout') $true 'Existing nonrepository is rejected'
  Assert-Equal ($nonrepoMessage -match 'git clone https://github.com/MeowB/bach\.git') $true 'Empty nonrepository receives clone command'
  Assert-Equal (@($script:gitCalls | Where-Object { $_ -match 'fetch' }).Count) 0 'Nonrepository does not fetch'
  $script:gitScenario = 'wrong-origin'
  $wrongOriginMessage = (Test-MeowskyDistrictRepository -Root $bachRoot -RepositoryUrl $expectedBachUrl 6>&1 | Out-String)
  Assert-Equal ($wrongOriginMessage -match 'Wrong origin') $true 'Wrong repository origin is rejected'
  Assert-Equal (@($script:gitCalls | Where-Object { $_ -match 'fetch' }).Count) 0 'Wrong origin does not fetch'
  $script:gitScenario = 'current'
  Assert-Equal (Test-MeowskyDistrictRepository -Root $bachRoot -RepositoryUrl $expectedBachUrl) $true 'Current checkout opens'
  $script:gitScenario = 'behind'
  $behindMessage = (Test-MeowskyDistrictRepository -Root $bachRoot -RepositoryUrl $expectedBachUrl 6>&1 | Out-String)
  Assert-Equal ($behindMessage -match 'pull --ff-only') $true 'Behind checkout receives pull command'
  $script:gitScenario = 'diverged'
  $divergedMessage = (Test-MeowskyDistrictRepository -Root $bachRoot -RepositoryUrl $expectedBachUrl 3>&1 6>&1 | Out-String)
  Assert-Equal ($divergedMessage -match 'diverged') $true 'Diverged checkout is reported'
  Assert-Equal ($divergedMessage -match 'pull --ff-only') $false 'Diverged checkout is not advised to pull'
  $script:gitScenario = 'offline'
  $offlineMessage = (Test-MeowskyDistrictRepository -Root $bachRoot -RepositoryUrl $expectedBachUrl 3>&1 6>&1 | Out-String)
  Assert-Equal ($offlineMessage -match 'Could not check remote updates') $true 'Offline checkout reports unknown update status'
  Assert-Equal ($offlineMessage -match 'True') $true 'Offline checkout can still open'
  Remove-Item Function:git
  $nativeGitRoot = Join-Path $fixture 'native-district'
  New-Item -ItemType Directory -Path $nativeGitRoot | Out-Null
  & git -C $nativeGitRoot init --quiet | Out-Null
  Assert-Equal $LASTEXITCODE 0 'District Git fixture initializes'
  & git -C $nativeGitRoot -c user.name=MeowskyTest -c user.email=meowsky@example.invalid commit --quiet --allow-empty -m 'Fixture'
  Assert-Equal $LASTEXITCODE 0 'District Git fixture has a commit'
  & git -C $nativeGitRoot branch -M main
  Assert-Equal $LASTEXITCODE 0 'District Git fixture has a main branch'
  & git -C $nativeGitRoot remote add origin $nativeGitRoot
  Assert-Equal $LASTEXITCODE 0 'District Git fixture has an origin'
  & git -C $nativeGitRoot fetch --quiet origin main
  Assert-Equal $LASTEXITCODE 0 'District Git fixture fetches origin'
  & git -C $nativeGitRoot branch --set-upstream-to=origin/main main | Out-Null
  Assert-Equal $LASTEXITCODE 0 'District Git fixture tracks origin'
  $verifiedUpstream = $null
  $originalHead = & git -C $nativeGitRoot rev-parse HEAD
  $originalStatus = & git -C $nativeGitRoot status --porcelain | Out-String
  $tree = & git -C $nativeGitRoot rev-parse 'HEAD^{tree}'
  $remoteCommit = & git -C $nativeGitRoot -c user.name=MeowskyTest -c user.email=meowsky@example.invalid commit-tree $tree -p $originalHead -m 'Remote update'
  Assert-Equal $LASTEXITCODE 0 'District fixture creates a remote commit'
  & git -C $nativeGitRoot update-ref refs/heads/remote-main $remoteCommit
  Assert-Equal $LASTEXITCODE 0 'District fixture publishes a separate remote branch'
  & git -C $nativeGitRoot config branch.main.merge refs/heads/remote-main
  Assert-Equal (Test-MeowskyDistrictRepository -Root $nativeGitRoot -RepositoryUrl $nativeGitRoot -VerifiedUpstream ([ref]$verifiedUpstream)) $true 'Native Git origin is accepted'
  $gitSummaryStub = ${function:Get-MeowskyGitSummary}
  . (Join-Path (Split-Path -Parent $PSScriptRoot) 'core/git.ps1')
  $fresh = Get-MeowskyGitSummary -Root $nativeGitRoot -VerifiedUpstream $verifiedUpstream
  Assert-Equal ($fresh -match 'ahead 0, behind 1 vs origin/remote-main \(verified \d{4}-') $true 'Fresh configured upstream reports behind count and verification time'
  $cached = Get-MeowskyGitSummary -Root $nativeGitRoot
  Assert-Equal ($cached -match 'behind 1 vs origin/remote-main \(cached; pull status unverified\)') $true 'Summary without a fetch labels cached counts'
  $offlineOrigin = Join-Path $fixture 'unavailable-origin'
  & git -C $nativeGitRoot remote set-url origin $offlineOrigin
  Assert-Equal (Test-MeowskyDistrictRepository -Root $nativeGitRoot -RepositoryUrl $offlineOrigin -VerifiedUpstream ([ref]$verifiedUpstream) 3>$null) $true 'Unavailable origin still allows launch'
  Assert-Equal ($null -eq $verifiedUpstream) $true 'Failed fetch clears prior verification'
  Assert-Equal (Get-MeowskyGitSummary -Root $nativeGitRoot -VerifiedUpstream $verifiedUpstream) ($cached.Replace("Origin: $nativeGitRoot", "Origin: $offlineOrigin")) 'Failed fetch retains cached counts'
  & git -C $nativeGitRoot branch --unset-upstream
  Assert-Equal ((Get-MeowskyGitSummary -Root $nativeGitRoot) -match 'Sync: unknown \(no upstream to compare\)') $true 'Missing upstream reports unknown'
  Assert-Equal (& git -C $nativeGitRoot rev-parse HEAD) $originalHead 'Startup keeps HEAD unchanged'
  Assert-Equal (& git -C $nativeGitRoot branch --show-current) 'main' 'Startup keeps the branch unchanged'
  Assert-Equal (& git -C $nativeGitRoot status --porcelain | Out-String) $originalStatus 'Startup keeps the working tree unchanged'
  Set-Item Function:Get-MeowskyGitSummary $gitSummaryStub
  Set-Item Function:Test-MeowskyDistrictRepository { param($Root, $RepositoryUrl) return $true }
  foreach ($district in @('bach', 'launchpad')) {
    Set-Location $project
    meowsky $district
    $districtRoot = Join-Path $env:WORK_HOME $district
    Assert-Equal (Get-Location).Path $districtRoot "$district working directory"
    $paneRoots = @()
    $districtPanes = @()
    for ($i = 0; $i -lt $script:terminalArgs.Count; $i++) {
      if ($script:terminalArgs[$i] -eq '-d') { $paneRoots += $script:terminalArgs[$i + 1] }
      if ($script:terminalArgs[$i] -eq '-EncodedCommand') {
        $pane = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($script:terminalArgs[$i + 1]))
        $districtPanes += $pane
        $errors = $null
        [void][Management.Automation.Language.Parser]::ParseInput($pane, [ref]$null, [ref]$errors)
        Assert-Equal $errors.Count 0 "$district pane script syntax"
      }
    }
    Assert-Equal $paneRoots.Count 2 "$district pane count"
    Assert-Equal $districtPanes.Count 2 "$district pane scripts"
    Assert-Equal (($paneRoots | Where-Object { $_ -ne $districtRoot }).Count) 0 "$district pane directories"
    $districtArgs = @($script:terminalArgs)
    for ($i = 0; $i -lt $districtArgs.Count; $i++) {
      if ($districtArgs[$i] -eq '-d') { $districtArgs[$i + 1] = '<root>' }
      if ($districtArgs[$i] -eq '-EncodedCommand') { $districtArgs[$i + 1] = '<script>' }
    }
    $expectedPaneStart = @('-d', '<root>')
    if ($district -eq 'bach') {
      $expectedPaneStart += @('--title', 'bach', '--suppressApplicationTitle')
    }
    $expectedPaneStart += @($pwshPath, '-NoLogo', '-NoExit', '-EncodedCommand', '<script>', ';')
    $expectedArgs = @(
      '--fullscreen', '-w', '-1',
      'new-tab'
      $expectedPaneStart
      'split-pane', '-V', '--size', '0.30'
      $expectedPaneStart
      'move-focus', 'left'
    )
    Assert-Equal ($districtArgs -join ',') ($expectedArgs -join ',') "$district one tab, two panes, 70/30 split and Codex focus"
    $fallbackPath = (Join-Path $repo 'powershell/profile.ps1').Replace("'", "''")
    $expectedShell = @"
if (-not (Get-Command meowsky -CommandType Function -ErrorAction SilentlyContinue)) {
  . '$fallbackPath'
}
Reset-MeowskyTerminalColors
"@
    Assert-Equal $districtPanes[1] $expectedShell "$district shell imports Meowsky only when profile startup leaves it unavailable"
    $normalizedCodex = $districtPanes[0] -replace "FromBase64String\('[^']+'\)", "FromBase64String('<prompt>')"
    $normalizedDevelopmentCodex = $developmentPanes[0] -replace "FromBase64String\('[^']+'\)", "FromBase64String('<prompt>')"
    Assert-Equal ($districtPanes[0].Contains($titleOverride)) ($district -eq 'bach') "$district title override scope"
    if ($district -eq 'launchpad') {
      $normalizedDevelopmentCodex = $normalizedDevelopmentCodex.Replace($titleOverride, '')
    }
    Assert-Equal $normalizedCodex $normalizedDevelopmentCodex "$district shares Codex startup without additional editor, server, or panel commands"
    $commandIndex = [Array]::IndexOf($script:terminalArgs, '-EncodedCommand')
    $decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($script:terminalArgs[$commandIndex + 1]))
    $promptPathEncoded = [regex]::Match($decoded, "FromBase64String\('([^']+)'\)").Groups[1].Value
    $promptPath = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($promptPathEncoded))
    $districtPrompt = Get-Content -Raw -LiteralPath $promptPath
    $expectedPrompt = (Get-Content -Raw -LiteralPath (Join-Path $repo "features/$district/startup.md")).
      Replace('$today', (Get-Date -Format 'yyyy-MM-dd')).
      Replace('$root', $districtRoot).
      Replace('$tree', (Get-MeowskyPromptTree -Root $districtRoot)).
      Replace('$gitStatus', 'Git fixture')
    Assert-Equal $districtPrompt $expectedPrompt "$district complete startup context preserved"
    if ($district -eq 'launchpad') {
      Assert-Equal ($districtPrompt -match '^# Launchpad workspace') $true 'Launchpad context selected'
      Assert-Equal ($districtPrompt -match 'software product opportunities and decisions before development') $true 'Launchpad software opportunity context selected'
      Assert-Equal ($districtPrompt -match "Read the repository's AGENTS.md") $true 'Launchpad repository instructions requested'
      Assert-Equal ($districtPrompt -match 'node dist/cli.js briefing') $true 'Launchpad saved briefing requested'
      Assert-Equal ($districtPrompt -match 'If it is empty, say so') $true 'Launchpad empty briefing handling'
      Assert-Equal ($districtPrompt -match 'node dist/cli.js start') $true 'Launchpad optional companion panel documented'
      Assert-Equal ($districtPrompt -match 'Do not start or resume an implementation Goal') $true 'Launchpad Goal remains user initiated'
      Assert-Equal ($districtPrompt -match 'current.md|income routes|earn a living') $false 'Launchpad excludes old district context'
      Assert-Equal ($districtPrompt -match '^# Bachelor workspace|Inspect `README.md` first') $false 'Launchpad excludes bachelor and development context'
    }
    Assert-Equal ($decoded -match 'Invoke-MeowskyCodex -Root \. -PromptPath \$promptPath') $true "$district passes prompt file to Codex"
    if ($district -eq 'bach') {
      Assert-Equal ($districtPrompt -match [regex]::Escape("$districtRoot\current.md")) $true 'Bachelor current state path'
      Assert-Equal ($districtPrompt -match 'read it first') $true 'Bachelor current state precedence'
      Assert-Equal ($districtPrompt -match 'If it is missing, say that no current state has been written') $true 'Bachelor missing state handling'
      Assert-Equal ($districtPrompt -match 'references/') $true 'Bachelor original references rule'
      Assert-Equal ($districtPrompt -match 'Approval of a draft does not authorize sending it') $true 'Bachelor human communication rule'
    }
    Assert-Equal ($districtPrompt -match '(?i)district|capsule') $false "$district startup uses project-specific wording"
    Assert-Equal (Test-Path -LiteralPath (Join-Path $districtRoot 'current.md')) $false "$district state remains absent"
    Assert-Equal (Test-Path -LiteralPath (Join-Path $districtRoot '.git')) $false "$district launch does not initialize Git"
    Remove-Item -LiteralPath $promptPath
  }
  Set-Location $project
  $env:WORK_HOME = ''
  meowsky ./
  Assert-Equal ($script:terminalArgs -contains $project) $true 'Current-directory workspace works without WORK_HOME'
  $commandIndex = [Array]::IndexOf($script:terminalArgs, '-EncodedCommand')
  $decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($script:terminalArgs[$commandIndex+1]))
  $promptPathEncoded = [regex]::Match($decoded, "FromBase64String\('([^']+)'\)").Groups[1].Value
  $promptPath = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($promptPathEncoded))
  Remove-Item -LiteralPath $promptPath
  $env:WORK_HOME = Join-Path $fixture 'work'
  meowsky .
  $commandIndex = [Array]::IndexOf($script:terminalArgs, '-EncodedCommand')
  $decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($script:terminalArgs[$commandIndex+1]))
  $promptPathEncoded = [regex]::Match($decoded, "FromBase64String\('([^']+)'\)").Groups[1].Value
  $promptPath = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($promptPathEncoded))
  Remove-Item -LiteralPath $promptPath
  # Removing a composed feature blocks workspace, not ordinary commands.
  $script:MeowskyFeatures.Remove('animate')
  Assert-Throws { meowsky ./ } "Workspace requires the 'animate' feature."
  $null = Capture { meowsky ptree 1 }
  $isolatedRuntime = Join-Path $fixture 'isolated'
  New-Item -ItemType Directory -Path (Join-Path $isolatedRuntime 'features') -Force | Out-Null
  foreach ($folder in @('core', 'powershell')) {
    Copy-Item -LiteralPath (Join-Path $repo $folder) -Destination $isolatedRuntime -Recurse
  }
  foreach ($folder in Get-ChildItem (Join-Path $repo 'features') -Directory) {
    if ($folder.Name -ne 'md') {
      Copy-Item -LiteralPath $folder.FullName -Destination (Join-Path $isolatedRuntime 'features') -Recurse
    }
  }
  @'
$ErrorActionPreference = 'Stop'
Remove-Item Alias:dev -ErrorAction Ignore
$Error.Clear()
. (Join-Path $PSScriptRoot 'powershell/profile.ps1')
if (Get-Alias dev -ErrorAction Ignore) { throw 'Removed dev alias was created.' }
if ($Error.Count -gt 0) { throw "PowerShell profile reported an error: $($Error[0])" }
meowsky dev
if ((Get-Location).Path -ne (Join-Path $env:WORK_HOME 'dev')) { throw 'meowsky dev did not enter dev/.' }
if ($script:MeowskyCommands.ContainsKey('md') -or $script:MeowskyCommands.ContainsKey('markdown')) { throw 'Removed feature still registered.' }
if (-not (meowsky pdf -h).Contains('meowsky pdf')) { throw 'Unrelated feature failed.' }
if ($script:MeowskyCommands.Count -ne 16) { throw 'Unexpected command count after feature removal.' }
'@ | Set-Content -LiteralPath (Join-Path $isolatedRuntime 'verify.ps1') -Encoding UTF8
  & powershell.exe -NoProfile -File (Join-Path $isolatedRuntime 'verify.ps1')
  Assert-Equal $LASTEXITCODE 0 'Fresh-profile feature removal without standalone dev alias'
  Write-Host "PASS: $checks regression checks."
} finally {
  Set-Location $originalLocation
  $env:LOCALAPPDATA = $originalLocalAppData
  $env:WORK_HOME = $originalWorkHome
  $env:MEOWSKY_DEVKIT_HOME = $originalDevkitHome
  $env:MEOWSKY_PANEL = $originalPanel
  $env:Path = $originalPath
  $env:MEOWSKY_C_TOOLCHAIN_BIN = $originalCompilerBin
  # The checked fixture path is uniquely created by this test under the system temp directory.
  if ((Split-Path $fixture -Parent) -eq ([IO.Path]::GetTempPath()).TrimEnd('\')) {
    Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue
  }
}
