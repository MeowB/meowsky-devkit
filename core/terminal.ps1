# Terminal colors come from the active identity scheme. Reset SGR foreground/background
# to the terminal defaults rather than selecting a ConsoleColor/ANSI palette slot.
function Reset-MeowskyTerminalColors {
  [Console]::Write(([char]27).ToString() + '[39;49m')
}

function Enable-MeowskyTerminalDirectoryReporting {
  # Wrap once, preserving the prompt that was installed before Meowsky loaded.
  if ($global:MeowskyTerminalPromptInstalled) { return }
  $global:MeowskyTerminalOriginalPrompt = $function:prompt
  $global:MeowskyTerminalPromptRenderer = $global:MeowskyTerminalOriginalPrompt
  function global:prompt {
    # Invoke first so the renderer sees the previous command's status.
    $meowskyPromptText = & $global:MeowskyTerminalPromptRenderer
    if ($global:MeowskyDirectoryPrompt -and $global:MeowskyDirectoryPrompt.Submitting) { return $meowskyPromptText }
    $meowskyLocation = $executionContext.SessionState.Path.CurrentLocation
    if ($meowskyLocation.Provider.Name -eq 'FileSystem') {
      $meowskyPath = $meowskyLocation.ProviderPath
      if ($meowskyPath -notmatch '[\x00-\x1f\x7f]') {
        $Host.UI.Write("$([char]27)]9;9;`"$meowskyPath`"$([char]27)\")
      }
    }
    $meowskyPromptText
  }
  $global:MeowskyTerminalPromptInstalled = $true
}

function Get-MeowskyDirectoryPromptText {
  $state = $global:MeowskyDirectoryPrompt
  $promptColor = ''
  $resetColor = ''
  if ($env:SSH_CONNECTION) {
    $promptColor = "$([char]27)[96m"
    $resetColor = "$([char]27)[39m"
  }
  if ($state.Submitting) { return "$promptColor$([char]0x2502)$resetColor  " }

  if (-not [Console]::IsOutputRedirected -and [Console]::CursorLeft -ne 0) {
    $Host.UI.WriteLine('')
  }
  $location = $executionContext.SessionState.Path.CurrentLocation.Path
  $previousCommand = Get-History -Count 1
  $reset = $previousCommand -and $previousCommand.Id -ne $state.HistoryId -and
    $previousCommand.CommandLine -match '^\s*(pwd|Get-Location|clear|cls|Clear-Host)\s*;?\s*(#.*)?$'
  if ($reset -or $state.Location -cne $location) {
    $Host.UI.WriteLine("$promptColor$([char]0x250C) $location$resetColor")
    $state.Location = $location
  }
  if ($previousCommand) { $state.HistoryId = $previousCommand.Id }
  "$promptColor$([char]0x2514)$([char]0x2500)$resetColor "
}

function Set-MeowskyDirectoryPrompt {
  param([bool]$Enabled = $true)

  if (-not $Enabled) {
    if (-not $global:MeowskyDirectoryPrompt) { return }
    $enter = Get-PSReadLineKeyHandler -Bound | Where-Object Key -eq 'Enter'
    if ($enter.Function -eq 'MeowskyAcceptLine') { Set-PSReadLineKeyHandler -Key Enter -Function AcceptLine }
    $global:MeowskyTerminalPromptRenderer = $global:MeowskyTerminalOriginalPrompt
    $global:MeowskyDirectoryPrompt = $null
    return
  }

  if ($global:MeowskyDirectoryPrompt -or $Host.Name -ne 'ConsoleHost' -or
      [Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or
      -not (Get-Command Get-PSReadLineKeyHandler -ErrorAction SilentlyContinue)) { return }

  # Preserve custom Enter handlers and Vi's separate insert and command bindings.
  $enter = Get-PSReadLineKeyHandler -Bound | Where-Object Key -eq 'Enter'
  if ($enter.Function -ne 'AcceptLine' -or (Get-PSReadLineOption).EditMode -eq 'Vi') { return }

  Set-PSReadLineKeyHandler -Key Enter -BriefDescription MeowskyAcceptLine -ScriptBlock {
    param($key, $arg)
    if ($global:MeowskyDirectoryPrompt) {
      $ast = $null
      $tokens = $null
      $errors = $null
      $cursor = $null
      [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$ast, [ref]$tokens, [ref]$errors, [ref]$cursor)
      # Let PSReadLine continue incomplete commands using its normal prompt.
      if ($ast.Extent.Text.Trim() -and -not ($errors | Where-Object IncompleteInput)) {
        $global:MeowskyDirectoryPrompt.Submitting = $true
        try {
          [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
        } catch [System.Management.Automation.MethodInvocationException] {
          # A prompt that has scrolled out of the console buffer cannot be redrawn.
        } finally {
          $global:MeowskyDirectoryPrompt.Submitting = $false
        }
      }
    }
    [Microsoft.PowerShell.PSConsoleReadLine]::AcceptLine($key, $arg)
  }
  $global:MeowskyDirectoryPrompt = @{ Location = $null; HistoryId = $null; Submitting = $false }
  $global:MeowskyTerminalPromptRenderer = ${function:Get-MeowskyDirectoryPromptText}
}
