# Keep this installed import path stable. Dot-sourcing preserves interactive scope.
$script:MeowskyRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$meowskyCompilerBin = $env:MEOWSKY_C_TOOLCHAIN_BIN
if ($meowskyCompilerBin -and [IO.Path]::IsPathRooted($meowskyCompilerBin) -and
    (Test-Path -LiteralPath (Join-Path $meowskyCompilerBin 'gcc.exe') -PathType Leaf) -and
    (Test-Path -LiteralPath (Join-Path $meowskyCompilerBin 'gdb.exe') -PathType Leaf)) {
  # The user PATH follows the machine PATH; put the selected DLL directory first for this shell.
  $meowskyCompilerBin = (Resolve-Path -LiteralPath $meowskyCompilerBin).Path.TrimEnd('\')
  $meowskyCompilerKey = $meowskyCompilerBin.Replace('/', '\').ToLowerInvariant()
  $otherPathEntries = @($env:Path -split ';' | Where-Object {
    if (-not $_.Trim()) { return $false }
    $expanded = [Environment]::ExpandEnvironmentVariables($_.Trim().Trim('"'))
    try { $expanded = [IO.Path]::GetFullPath($expanded) } catch { }
    $expanded.Replace('/', '\').TrimEnd('\').ToLowerInvariant() -ne $meowskyCompilerKey
  })
  $env:Path = (@($meowskyCompilerBin) + $otherPathEntries) -join ';'
}
foreach ($coreFile in @('paths', 'terminal', 'git', 'directory-tree', 'feature-loader', 'cli', 'completion')) {
  . (Join-Path $script:MeowskyRoot "core/$coreFile.ps1")
}
Enable-MeowskyTerminalDirectoryReporting
$meowskyElevatedColors = Enable-MeowskyElevatedTerminalColors
if ($meowskyElevatedColors) {
  $meowskyElevatedRed = $PSStyle.Foreground.FromRgb(255, 80, 80)
  foreach ($meowskyFormatColor in $PSStyle.Formatting.PSObject.Properties) {
    $meowskyFormatColor.Value = $meowskyElevatedRed
  }
}
if (Get-Module -ListAvailable -Name PSReadLine) {
  Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
  if (-not [Console]::IsOutputRedirected -and
      (Get-Command Set-PSReadLineOption).Parameters.ContainsKey('PredictionSource')) {
    try {
      Set-PSReadLineOption -PredictionSource History -PredictionViewStyle InlineView -ErrorAction Stop
    } catch [System.ArgumentException] {
      # PSReadLine rejects predictions when the console lacks virtual terminal support.
    }
  }
  # Use bright ANSI slots so input highlighting follows the active Terminal palette.
  $meowskyEscape = [char]27
  $meowskyInputColors = @{
    Default = "${meowskyEscape}[39m"
    Comment = "${meowskyEscape}[90m"
    Keyword = "${meowskyEscape}[92m"
    Command = "${meowskyEscape}[96m"
    String = "${meowskyEscape}[93m"
    Number = "${meowskyEscape}[95m"
    Variable = "${meowskyEscape}[97m"
    Operator = "${meowskyEscape}[97m"
    Parameter = "${meowskyEscape}[94m"
    Type = "${meowskyEscape}[94m"
    Member = "${meowskyEscape}[96m"
    Error = "${meowskyEscape}[91m"
  }
  if ($meowskyElevatedColors) {
    foreach ($meowskyColorOption in (Get-PSReadLineOption).PSObject.Properties.Name -like '*Color') {
      $meowskyColorKey = $meowskyColorOption -replace '(Token)?Color$'
      $meowskyInputColors[$meowskyColorKey] = $meowskyElevatedRed
    }
    $meowskyInputColors.Selection += "${meowskyEscape}[7m"
    if ($meowskyInputColors.ContainsKey('ListPredictionSelected')) {
      $meowskyInputColors.ListPredictionSelected += "${meowskyEscape}[7m"
    }
  }
  Set-PSReadLineOption -Colors $meowskyInputColors
  if ($env:MEOWSKY_DIRECTORY_PROMPT -ne 'off') { Set-MeowskyDirectoryPrompt }
}
