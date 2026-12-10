# Installer state transitions use only temporary profiles and mocked environment scopes.
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
. (Join-Path $repo 'scripts/installer/windows-environment.ps1')
. (Join-Path $repo 'scripts/installer/windows-files.ps1')
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('meowsky-installer-tests-' + [guid]::NewGuid().ToString('N'))
$checks = 0

function Assert-True([bool]$Condition, [string]$Label) {
  if (-not $Condition) { throw "$Label failed" }
  $script:checks++
}

function Assert-Throws([scriptblock]$Action, [string]$Label) {
  $threw = $false
  try { & $Action } catch { $threw = $true }
  Assert-True $threw $Label
}

try {
  if ($PSVersionTable.PSVersion.Major -lt 7) {
    Assert-Throws { Get-MeowskySetupPowerShell } 'Windows PowerShell 5.1 is rejected by setup preflight'
  } else {
    $probe = Get-MeowskySetupPowerShell
    Assert-True ($probe.ProfilePath -eq $PROFILE.CurrentUserCurrentHost) 'Setup uses the PowerShell 7 console profile reported by the child'
    & {
      function Get-Command { return $null }
      Assert-Throws { Get-MeowskySetupPowerShell } 'Setup rejects a missing pwsh.exe'
    }
    & {
      function Get-Command { @{ Source = (Join-Path $fixture 'unlaunchable pwsh.exe') } }
      Assert-Throws { Get-MeowskySetupPowerShell } 'Setup rejects an executable it cannot launch'
    }
  }

  # Mock policy cmdlets so no test changes the user's actual execution policy.
  . (Join-Path $repo 'scripts/installer/features/profile.ps1')
  function Get-ExecutionPolicy {
    param([string]$Scope)
    $script:policyState[$Scope]
  }
  function Set-ExecutionPolicy {
    param([string]$Scope, [string]$ExecutionPolicy, [switch]$Force, [string]$ErrorAction)
    $script:policyWrites++
    if (-not $script:policyWriteFails) { $script:policyState[$Scope] = $ExecutionPolicy }
  }
  $script:policyState = @{ MachinePolicy = 'Undefined'; UserPolicy = 'Undefined'; CurrentUser = 'Undefined'; LocalMachine = 'Undefined'; Process = 'Bypass' }
  $script:policyWrites = 0
  $script:policyWriteFails = $false
  Initialize-MeowskyProfileExecutionPolicy
  Assert-True ($script:policyState.CurrentUser -eq 'RemoteSigned' -and $script:policyWrites -eq 1) 'Default restrictive policy repaired despite bootstrap Bypass'
  Initialize-MeowskyProfileExecutionPolicy
  Assert-True ($script:policyWrites -eq 1) 'Policy setup is idempotent'
  foreach ($policy in @('RemoteSigned', 'Unrestricted', 'Bypass')) {
    $script:policyState.CurrentUser = $policy
    Initialize-MeowskyProfileExecutionPolicy
    Assert-True ($script:policyState.CurrentUser -eq $policy -and $script:policyWrites -eq 1) "Explicit $policy preserved"
  }
  foreach ($scope in @('MachinePolicy', 'UserPolicy', 'CurrentUser', 'LocalMachine')) {
    foreach ($policy in @('Restricted', 'AllSigned')) {
      foreach ($key in @($script:policyState.Keys)) { $script:policyState[$key] = 'Undefined' }
      $script:policyState[$scope] = $policy
      Assert-Throws { Initialize-MeowskyProfileExecutionPolicy } "Explicit $scope $policy reported"
      Assert-True ($script:policyWrites -eq 1 -and $script:policyState[$scope] -eq $policy) 'Restrictive policy not overwritten'
    }
  }
  foreach ($key in @($script:policyState.Keys)) { $script:policyState[$key] = 'Undefined' }
  $script:policyWriteFails = $true
  Assert-Throws { Initialize-MeowskyProfileExecutionPolicy } 'Failed policy persistence detected'
  Remove-Item Function:Get-ExecutionPolicy, Function:Set-ExecutionPolicy

  $checkoutA = Join-Path $fixture 'checkout-a'
  $checkoutB = Join-Path $fixture 'checkout-b'
  foreach ($root in @($checkoutA, $checkoutB)) {
    $entry = Join-Path $root 'powershell/profile.ps1'
    New-Item -ItemType Directory -Path (Split-Path $entry -Parent) -Force | Out-Null
    [IO.File]::WriteAllText($entry, 'function meowsky { "fixture command" }')
    $nvimRoot = Join-Path $root 'nvim'
    New-Item -ItemType Directory -Path (Join-Path $nvimRoot 'lua/meowsky') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $nvimRoot 'init.lua'), "config from $root")
    [IO.File]::WriteAllText((Join-Path $nvimRoot 'lua/meowsky/c.lua'), "C config from $root")
  }
  $profile = Join-Path $fixture 'WindowsPowerShell/Microsoft.PowerShell_profile.ps1'
  New-Item -ItemType Directory -Path (Split-Path $profile -Parent) -Force | Out-Null
  $legacy = "# User content`r`nfunction Keep-Me { 42 }`r`nSet-PSReadLineOption -EditMode Windows`r`n# Meowsky Devkit repo profile`r`n. `"$checkoutA\powershell\profile.ps1`"`r`n`r`n# Meowsky Devkit`r`n. `"$checkoutA\powershell\profile.ps1`"`r`n"
  [IO.File]::WriteAllText($profile, $legacy)
  Install-MeowskyProfileImport -Path $profile -RepoRoot $checkoutA
  $content = (Get-MeowskyProfileText $profile).Text
  Assert-True ($content.Contains('function Keep-Me { 42 }')) 'Unrelated profile content preserved'
  Assert-True ($content.Contains('Set-PSReadLineOption -EditMode Windows')) 'Unrelated PSReadLine setting preserved'
  Assert-True ([regex]::Matches($content, '# >>> Meowsky DevKit managed import >>>').Count -eq 1) 'One managed import after legacy cleanup'
  Assert-True ([regex]::Matches($content, [regex]::Escape((Join-Path $checkoutA 'powershell/profile.ps1'))).Count -eq 1) 'One checkout import after legacy cleanup'
  $backups = @(Get-ChildItem -LiteralPath (Split-Path $profile -Parent) -Filter 'Microsoft.PowerShell_profile.ps1.meowsky-backup-*')
  Assert-True ($backups.Count -eq 1) 'Existing profile backed up'
  Assert-True ((Get-MeowskyProfileText $backups[0].FullName).Text -eq $legacy) 'Backup preserves original profile'

  Install-MeowskyProfileImport -Path $profile -RepoRoot $checkoutA
  $rerunBackups = @(Get-ChildItem -LiteralPath (Split-Path $profile -Parent) -Filter 'Microsoft.PowerShell_profile.ps1.meowsky-backup-*')
  Assert-True ($rerunBackups.Count -eq 1) 'Same-checkout rerun makes no backup or edit'
  Install-MeowskyProfileImport -Path $profile -RepoRoot $checkoutB
  $relocated = (Get-MeowskyProfileText $profile).Text
  Assert-True ($relocated.Contains((Join-Path $checkoutB 'powershell/profile.ps1'))) 'Relocated checkout selected'
  Assert-True (-not $relocated.Contains((Join-Path $checkoutA 'powershell/profile.ps1'))) 'Old managed checkout removed'
  Assert-True (@(Get-ChildItem -LiteralPath (Split-Path $profile -Parent) -Filter 'Microsoft.PowerShell_profile.ps1.meowsky-backup-*').Count -eq 2) 'Relocation backed up profile'
  $probe = ". '$($profile.Replace("'", "''"))'; if (-not (Get-Command meowsky -CommandType Function -ErrorAction SilentlyContinue)) { exit 7 }; 'DISCOVERED'"
  $fresh = & powershell.exe -NoProfile -NonInteractive -Command $probe
  Assert-True ($LASTEXITCODE -eq 0 -and ($fresh -contains 'DISCOVERED')) 'Relocated profile loads in a fresh PowerShell process'

  $profile7 = Join-Path $fixture 'PowerShell/Microsoft.PowerShell_profile.ps1'
  $previousLegacyProfile = (Get-FileHash -LiteralPath $profile).Hash
  & {
    $repoRoot = $checkoutB
    $setupPowerShell = @{ ProfilePath = $profile7; Executable = 'C:\Fixture\pwsh.exe' }
    function Invoke-QuietNativeCommand {
      param($Label, $FilePath, $Arguments)
      Assert-True ($Label -eq 'configure-pwsh-profile-policy' -and
        $FilePath -eq $setupPowerShell.Executable -and $Arguments -contains '-NoProfile') 'Policy check targets the selected PowerShell 7 executable'
    }
    Install-MeowskyProfile
    Install-MeowskyProfile
  }
  Assert-True ((Get-MeowskyProfileText $profile7).Text.Contains((Join-Path $checkoutB 'powershell/profile.ps1'))) 'New PowerShell 7 profile fixture'
  Assert-True (([regex]::Matches((Get-MeowskyProfileText $profile7).Text, '# >>> Meowsky DevKit managed import >>>')).Count -eq 1) 'PowerShell 7 profile registration is idempotent'
  Assert-True ((Get-FileHash -LiteralPath $profile).Hash -eq $previousLegacyProfile) 'PowerShell 5.1 profile is preserved by setup'
  if ($PSVersionTable.PSVersion.Major -ge 7) {
    $fixtureProfileLiteral = $profile7.Replace("'", "''")
    $probe = ". '$fixtureProfileLiteral'; if (-not (Get-Command meowsky -CommandType Function -ErrorAction SilentlyContinue)) { exit 7 }; 'DISCOVERED'"
    $fresh = & pwsh.exe -NoProfile -NonInteractive -Command $probe
    Assert-True ($LASTEXITCODE -eq 0 -and ($fresh -contains 'DISCOVERED')) 'Managed profile loads Meowsky in a fresh PowerShell 7 process'
  }
  $ambiguous = Join-Path $fixture 'ambiguous/profile.ps1'
  New-Item -ItemType Directory -Path (Split-Path $ambiguous -Parent) -Force | Out-Null
  $custom = ". `"$checkoutA\powershell\profile.ps1`"`r`nWrite-Host 'Keep this'`r`n"
  [IO.File]::WriteAllText($ambiguous, $custom)
  Assert-Throws { Install-MeowskyProfileImport -Path $ambiguous -RepoRoot $checkoutB } 'Ambiguous import reported'
  Assert-True (([IO.File]::ReadAllText($ambiguous)) -eq $custom) 'Ambiguous import untouched'
  [IO.File]::WriteAllText($ambiguous, ". $checkoutA\powershell\profile.ps1`r`n")
  Assert-Throws { Install-MeowskyProfileImport -Path $ambiguous -RepoRoot $checkoutB } 'Unquoted ambiguous import reported'

  $nvimConfig = Join-Path $fixture 'nvim-user'
  Install-MeowskyNvimConfiguration -RepoRoot $checkoutA -ConfigRoot $nvimConfig
  $marker = Join-Path $nvimConfig '.meowsky-managed.json'
  Assert-True (Test-Path -LiteralPath $marker -PathType Leaf) 'Neovim ownership recorded'
  [IO.File]::WriteAllText((Join-Path $nvimConfig 'other.lua'), 'preserve unrelated file')
  $markerBefore = (Get-Item -LiteralPath $marker).LastWriteTimeUtc
  Install-MeowskyNvimConfiguration -RepoRoot $checkoutA -ConfigRoot $nvimConfig
  Assert-True ((Get-Item -LiteralPath $marker).LastWriteTimeUtc -eq $markerBefore) 'Same-checkout Neovim rerun is unchanged'
  Install-MeowskyNvimConfiguration -RepoRoot $checkoutB -ConfigRoot $nvimConfig
  Assert-True (([IO.File]::ReadAllText((Join-Path $nvimConfig 'init.lua'))) -eq "config from $checkoutB") 'Managed Neovim config relocates'
  Assert-True (@(Get-ChildItem -LiteralPath $nvimConfig -Filter 'init.lua.meowsky-backup-*').Count -eq 1) 'Changed Neovim config backed up'
  Assert-True (([IO.File]::ReadAllText((Join-Path $nvimConfig 'other.lua'))) -eq 'preserve unrelated file') 'Unrelated Neovim file preserved'
  $cModule = Join-Path $nvimConfig 'lua/meowsky/c.lua'
  [IO.File]::WriteAllText($cModule, 'user-edited C config')
  Assert-Throws { Install-MeowskyNvimConfiguration -RepoRoot $checkoutA -ConfigRoot $nvimConfig } 'User-edited managed Neovim config is preserved'
  Assert-True (([IO.File]::ReadAllText($cModule)) -eq 'user-edited C config') 'User-edited C config untouched'
  $unmanaged = Join-Path $fixture 'unmanaged-nvim'
  New-Item -ItemType Directory -Path $unmanaged | Out-Null
  [IO.File]::WriteAllText((Join-Path $unmanaged 'init.lua'), 'unrelated Neovim config')
  Assert-Throws { Install-MeowskyNvimConfiguration -RepoRoot $checkoutA -ConfigRoot $unmanaged } 'Unmanaged Neovim config blocks replacement'

  $bin = Join-Path $fixture 'toolchain/bin'
  New-Item -ItemType Directory -Path $bin -Force | Out-Null
  [IO.File]::WriteAllText((Join-Path $bin 'gcc.exe'), '')
  [IO.File]::WriteAllText((Join-Path $bin 'gdb.exe'), '')
  $script:pathState = @{ Process = "$bin;C:\Other"; User = 'C:\Existing'; Machine = 'C:\Windows' }
  function Get-MeowskyEnvironmentPath { param([string]$Scope) return $script:pathState[$Scope] }
  function Set-MeowskyEnvironmentPath { param([string]$Scope, [string]$Value) $script:pathState[$Scope] = $Value }
  Ensure-MeowskyPersistentPath -Directory $bin | Out-Null
  Assert-True (Test-MeowskyPathContains $script:pathState.User $bin) 'Existing process toolchain persisted to user PATH'
  Assert-True ($script:pathState.User.StartsWith('C:\Existing;')) 'Unrelated user PATH preserved'
  Ensure-MeowskyPersistentPath -Directory $bin | Out-Null
  $binKey = Get-MeowskyPathKey $bin
  Assert-True (@($script:pathState.User -split ';' | Where-Object { (Get-MeowskyPathKey $_) -eq $binKey }).Count -eq 1) 'Rerun adds no duplicate PATH entry'
  Assert-True ((Get-MeowskyPathKey (Get-MeowskyFreshPathCommand 'gcc.exe')) -eq (Get-MeowskyPathKey (Join-Path $bin 'gcc.exe'))) 'Fresh PATH command discovery'
  $script:toolchainState = @{ User = ''; Process = '' }
  $script:toolchainWrites = 0
  function Get-MeowskyToolchainDirectory { param([string]$Scope) return $script:toolchainState[$Scope] }
  function Set-MeowskyToolchainDirectory { param([string]$Scope, [string]$Directory) $script:toolchainState[$Scope] = $Directory; $script:toolchainWrites++ }
  $script:pathState.Process = "C:\Program Files\PostgreSQL\17\bin;$bin;C:\Other;$($bin.ToUpperInvariant().Replace('\', '/'))\"
  Ensure-MeowskyCompilerEnvironment -Directory $bin | Out-Null
  Assert-True ((Get-MeowskyPathKey (($script:pathState.Process -split ';')[0])) -eq $binKey) 'Selected compiler precedes conflicting machine PATH entries'
  Assert-True (@($script:pathState.Process -split ';' | Where-Object { (Get-MeowskyPathKey $_) -eq $binKey }).Count -eq 1) 'Selected compiler has one process PATH entry'
  Assert-True ((Get-MeowskyPathKey $script:toolchainState.User) -eq $binKey) 'Selected compiler persisted for fresh PowerShell'
  $preferredPath = $script:pathState.Process
  $writesBeforeRerun = $script:toolchainWrites
  Ensure-MeowskyCompilerEnvironment -Directory $bin | Out-Null
  Assert-True ($script:pathState.Process -eq $preferredPath) 'Repeated compiler setup preserves PATH ordering'
  Assert-True ($script:toolchainWrites -eq $writesBeforeRerun) 'Repeated compiler setup does not rewrite environment variables'
  $script:toolchainState.User = ''
  function Set-MeowskyToolchainDirectory { param([string]$Scope, [string]$Directory) if ($Scope -ne 'User') { $script:toolchainState[$Scope] = $Directory } }
  Assert-Throws { Ensure-MeowskyCompilerEnvironment -Directory $bin | Out-Null } 'Failed compiler selection persistence is detected'
  $script:pathState.User = 'C:\Existing'
  $script:pathState.Machine = $bin.ToUpperInvariant().Replace('\', '/') + '\'
  Ensure-MeowskyPersistentPath -Directory $bin | Out-Null
  Assert-True ($script:pathState.User -eq 'C:\Existing') 'Equivalent Machine PATH entry is reused'
  $script:pathState.Machine = 'C:\Windows'
  $script:pathState.Process = 'C:\Other'
  $script:pathState.User = "C:\Existing;$bin"
  Sync-MeowskyProcessPath
  Assert-True (Test-MeowskyPathContains $script:pathState.Process $bin) 'Persistent PATH available to installer process'
  Assert-Throws { Ensure-MeowskyPersistentPath -Directory (Join-Path $fixture 'missing') } 'Missing toolchain directory fails'
  function Set-MeowskyEnvironmentPath {
    param([string]$Scope, [string]$Value)
    if ($Scope -ne 'User') { $script:pathState[$Scope] = $Value }
  }
  $script:pathState.User = 'C:\Existing'
  Assert-Throws { Ensure-MeowskyPersistentPath -Directory $bin | Out-Null } 'Failed PATH persistence is detected'
  $roots = @(Get-MeowskyMsys2Roots -PreferredRoot $checkoutB)
  Assert-True ((Get-MeowskyPathKey $roots[0]) -eq (Get-MeowskyPathKey $checkoutB)) 'Relocated MSYS2 root takes priority'

  $logRoot = Join-Path $fixture 'logs'
  New-Item -ItemType Directory -Path $logRoot | Out-Null
  . (Join-Path $repo 'scripts/installer/windows-process.ps1')
  Assert-True ((Get-Command Invoke-QuietNativeCommand -CommandType Function) -ne $null) 'Native command logger found'
  Assert-Throws { Invoke-QuietNativeCommand -Label 'empty-output' -FilePath 'powershell.exe' -Arguments @('-NoProfile', '-Command', 'exit 9') | Out-Null } 'Silent native failure is reported'
  $failureLog = Get-ChildItem -LiteralPath $logRoot -Filter '*empty-output.log' | Select-Object -First 1
  Assert-True ($failureLog -and ([IO.File]::ReadAllText($failureLog.FullName) -match 'Exit code: 9')) 'Silent native failure creates a useful log'

  Assert-True ((Get-Command Invoke-MeowskyFreshPowerShellCommand -CommandType Function) -ne $null) 'Fresh PowerShell verifier found'
  $script:pathState = @{ Machine = 'C:\Machine'; User = "$bin;C:\User"; Process = 'C:\Current' }
  $script:toolchainState = @{ User = $bin; Process = 'C:\Old' }
  function Invoke-QuietNativeCommand {
    param([string]$Label, [string]$FilePath, [string[]]$Arguments)
    return @{ Path = (Get-MeowskyEnvironmentPath -Scope Process); Toolchain = (Get-MeowskyToolchainDirectory -Scope Process) }
  }
  $freshState = Invoke-MeowskyFreshPowerShellCommand -Label 'fixture' -FilePath 'powershell.exe' -Arguments @('-NoProfile')
  Assert-True ($freshState.Path -eq "C:\Machine;$bin;C:\User") 'Fresh shell starts with persistent PATH ordering'
  Assert-True ((Get-MeowskyPathKey $freshState.Toolchain) -eq $binKey) 'Fresh shell inherits persisted toolchain selection'
  Assert-True ($script:pathState.Process -eq 'C:\Current' -and $script:toolchainState.Process -eq 'C:\Old') 'Installer process environment restored after fresh check'

  . (Join-Path $repo 'scripts/installer/features/zig.ps1')
  $tools = Join-Path $fixture "compiler wrappers"
  New-Item -ItemType Directory -Path $tools | Out-Null
  $script:zigPath = Join-Path $fixture 'fake zig.ps1'
  @'
[pscustomobject]@{ Major = $PSVersionTable.PSVersion.Major; Arguments = @($args) } | ConvertTo-Json -Compress
exit 23
'@ | Set-Content -LiteralPath $script:zigPath -Encoding ASCII
  Install-MeowskyZigWrappers
  $hasPwsh = Get-Command pwsh.exe -CommandType Application -ErrorAction SilentlyContinue
  foreach ($driver in @('cc', 'c++')) {
    $wrapper = Join-Path $tools "$driver.cmd"
    $command = (Get-Content -Raw -LiteralPath $wrapper).Trim()
    $expectedCommand = '@pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0{0}.ps1" %*' -f $driver
    Assert-True ($command -ceq $expectedCommand) "$driver launches PowerShell 7 and resolves its companion script relative to itself"
    if ($hasPwsh) {
      $output = & $wrapper '-target' 'discard-first' '--target' 'discard-second' 'x86_64-pc-windows-msvc' '-c' 'source with spaces.c'
      Assert-True ($LASTEXITCODE -eq 23) "$driver propagates the compiler exit code"
      $invocation = $output | ConvertFrom-Json
      Assert-True ($invocation.Major -eq 7) "$driver runs in PowerShell 7"
      Assert-True (($invocation.Arguments -join '|') -ceq "$driver|-c|source with spaces.c") "$driver filters target arguments and forwards the source path"
    }
  }
  if (-not $hasPwsh) { Write-Host 'SKIP: Zig wrapper execution requires pwsh.exe.' }

  # Exercise the installer's real compiler decision function with side effects mocked.
  . (Join-Path $repo 'scripts/installer/features/compiler.ps1')
  $Msys2Root = ''
  $script:fakeCommandsPresent = $true
  $script:healthyPair = $true
  $script:fakeRoot = Join-Path $fixture 'missing-msys2'
  $script:packageInstalls = 0
  $script:ensuredBin = ''
  function Get-Command {
    param([string]$Name)
    if ($Name -in @('gcc.exe', 'gdb.exe')) {
      if ($script:fakeCommandsPresent) { return @{ Source = Join-Path $bin $Name } }
      return $null
    }
    Microsoft.PowerShell.Core\Get-Command $Name -ErrorAction SilentlyContinue
  }
  function Test-CCompilerPair { param([string]$Directory) return $script:healthyPair }
  function Ensure-MeowskyCompilerEnvironment { param([string]$Directory) $script:ensuredBin = $Directory; return $Directory }
  function Get-MeowskyMsys2Roots { param([string]$PreferredRoot) return $script:fakeRoot }
  function Install-WinGetPackage { $script:packageInstalls++; return $true }
  Initialize-CCompiler
  Assert-True ((Get-MeowskyPathKey $script:ensuredBin) -eq (Get-MeowskyPathKey $bin)) 'Healthy existing compiler is persisted'
  Assert-True ($script:packageInstalls -eq 0) 'Healthy compiler triggers no installation'
  $script:fakeCommandsPresent = $false
  $script:healthyPair = $false
  Assert-Throws { Initialize-CCompiler } 'Missing compiler and MSYS2 root fails clearly'
  Assert-True ($script:packageInstalls -eq 1) 'Missing toolchain tries package installation once'

  . (Join-Path $repo 'scripts/installer/features/python.ps1')
  $script:pythonCandidate = Join-Path $bin 'python.exe'
  $script:pythonHealthy = $true
  $script:pythonPackageInstalled = $false
  $script:pythonInstalls = 0
  $script:pythonPathRefreshes = 0
  function Get-MeowskyFreshPathCommand { param([string]$Name) return $script:pythonCandidate }
  function Test-WinGetPackageInstalled { param([string]$Id) return $script:pythonPackageInstalled }
  function Sync-MeowskyProcessPath { $script:pythonPathRefreshes++ }
  function Invoke-QuietNativeCommand {
    param([string]$Label, [string]$FilePath, [string[]]$Arguments)
    if ($Label -eq 'install-python') {
      Assert-True ($FilePath -eq 'winget.exe' -and $Arguments -contains 'Python.Python.3.13') 'WinGet receives the Python package ID'
      $script:pythonInstalls++
      $script:pythonCandidate = Join-Path $bin 'python.exe'
      $script:pythonPackageInstalled = $true
    } elseif (-not $script:pythonHealthy) {
      throw 'Interpreter probe failed'
    }
    return @{ Output = '3.13.1'; ExitCode = 0 }
  }
  Install-MeowskyPython
  Assert-True ($script:pythonInstalls -eq 0) 'Healthy Python is reused'
  $script:pythonCandidate = $null
  Install-MeowskyPython
  Assert-True ($script:pythonInstalls -eq 1 -and $script:pythonPathRefreshes -eq 1) 'Missing Python triggers installation and PATH refresh'
  $script:pythonCandidate = Join-Path $fixture 'WindowsApps/python.exe'
  $script:pythonHealthy = $false
  Assert-Throws { Install-MeowskyPython } 'Unusable Python still fails after the package is installed'
  Assert-True ($script:pythonInstalls -eq 1) 'Existing Python package is not reinstalled for a PATH conflict'

  $installerRoot = Join-Path $repo 'scripts/installer'
  $manifest = Import-PowerShellDataFile (Join-Path $installerRoot 'windows-features.psd1')
  Assert-True ($manifest.Version -eq 1 -and $manifest.Order.Count -eq 15) 'Windows installation manifest version and steps'
  $terminalStep = $manifest.Steps['terminal-directory']
  Assert-True ($terminalStep.Script -eq 'terminal.ps1' -and $terminalStep.Handler -eq 'Install-MeowskyTerminalDirectory') 'Terminal directory step uses its installer module and handler'
  Assert-True (@($terminalStep.Requires).Count -eq 1 -and $terminalStep.Requires[0] -eq 'profile-import') 'Terminal directory step requires the PowerShell profile'
  $seenSteps = @{}
  $loadedModules = @{}
  foreach ($name in $manifest.Order) {
    Assert-True (-not $seenSteps.ContainsKey($name)) "Unique installation step $name"
    Assert-True ($manifest.Steps.ContainsKey($name)) "Declared installation step $name"
    $step = $manifest.Steps[$name]
    foreach ($required in @($step.Requires)) {
      Assert-True ($seenSteps.ContainsKey($required)) "Technical dependency $required precedes $name"
    }
    $module = Join-Path $installerRoot (Join-Path 'features' $step.Script)
    Assert-True (Test-Path -LiteralPath $module -PathType Leaf) "Module exists for $name"
    if (-not $loadedModules.ContainsKey($module)) {
      . $module
      $loadedModules[$module] = $true
    }
    Assert-True ((Get-Command $step.Handler -CommandType Function -ErrorAction SilentlyContinue) -ne $null) "Handler exists for $name"
    $seenSteps[$name] = $true
  }
  Assert-True ($seenSteps.Count -eq $manifest.Steps.Count) 'Every manifest step is ordered'
  $parseErrors = $null
  [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'scripts/install-windows.ps1'), [ref]$null, [ref]$parseErrors) | Out-Null
  Assert-True ($parseErrors.Count -eq 0) 'Windows installer parses in PowerShell'
  Write-Host "PASS: $checks Windows installer fixture checks."
} finally {
  $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\', '/')
  $target = [IO.Path]::GetFullPath($fixture)
  if (-not $target.StartsWith($tempRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to remove a test fixture outside the temporary directory: $target"
  }
  if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
}
