Set-StrictMode -Version Latest

function Get-OrchestratedChatModeDefinition {
    [pscustomobject]@{
        Policy = 'ORCHESTRATED_WORK_CHAT_V1'
        ThreadSources = @('agent_created_thread')
        DelegationTools = @('create_thread', 'send_message_to_thread')
        AllowedRoles = @('user', 'orchestrator', 'assistant')
        CutoffRoles = @('user', 'orchestrator')
    }
}

function ConvertFrom-CodexDelegationRecord {
    param([Parameter(Mandatory)]$Record)

    if (
        [string]$Record.type -ne 'response_item' -or
        [string]$Record.payload.type -ne 'function_call_output' -or
        [string]$Record.payload.name -notin @('create_thread', 'send_message_to_thread')
    ) {
        return $null
    }

    $output = [string]$Record.payload.output
    $match = [regex]::Match(
        $output,
        '(?s)^\s*<codex_delegation>\s*<source_thread_id>(?<source>.*?)</source_thread_id>\s*<input>(?<input>.*)</input>\s*</codex_delegation>\s*$'
    )
    if (-not $match.Success) {
        throw "SEMANTIC_GATE_FAIL: Delegationsdatensatz '$([string]$Record.payload.id)' hat ein unbekanntes Format."
    }

    $sourceThreadId = [Net.WebUtility]::HtmlDecode($match.Groups['source'].Value.Trim())
    $inputText = [Net.WebUtility]::HtmlDecode($match.Groups['input'].Value)
    if (-not $sourceThreadId -or [string]::IsNullOrWhiteSpace($inputText)) {
        throw "SEMANTIC_GATE_FAIL: Delegationsdatensatz '$([string]$Record.payload.id)' ist unvollstaendig."
    }

    [pscustomobject]@{
        SourceId = [string]$Record.payload.id
        SourceThreadId = $sourceThreadId
        Text = $inputText
        ToolName = [string]$Record.payload.name
    }
}
