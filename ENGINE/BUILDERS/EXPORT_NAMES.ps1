function ConvertTo-NormalizedName {
    param([AllowEmptyString()][string]$Text)

    $value = $Text.Trim().Normalize([Text.NormalizationForm]::FormC)
    $value = $value -replace '^X_(?=(?:CDX(?:_PC|_SCH)?_|CLD_⛔_|UNK_⚠️?_)|.+_(?:GPT|CLAUDE)\d{6}_EXP\d{6}_\d{4}(?:_R\d+)?$)', ''
    $value = $value -replace '^(?:CDX(?:_PC|_SCH)?_|CLD_⛔_|UNK_⚠️?_)+', ''
    $value = $value -replace '_(?:GPT|CLAUDE)\d{6}_EXP\d{6}_\d{4}(?:_R\d+)?$', ''
    $value = $value.ToUpperInvariant().Replace('Ä', 'AE').Replace('Ö', 'OE').Replace('Ü', 'UE').Replace('ß', 'SS').Replace('ẞ', 'SS')
    $value = $value.Normalize([Text.NormalizationForm]::FormD)
    $value = [regex]::Replace($value, '\p{Mn}', '')
    $value = [regex]::Replace($value, '[^A-Z0-9]+', '_').Trim('_')
    if (-not $value) { return 'UNTITLED_CHAT' }
    if ($value.Length -gt 80) { return $value.Substring(0, 80).TrimEnd('_') }
    return $value
}
