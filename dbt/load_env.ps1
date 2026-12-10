param([string]$EnvFile = (Join-Path $PSScriptRoot ".env"))

if (-not (Test-Path $EnvFile)) {
    throw "Env file not found: $EnvFile (copy .env.example to .env first)"
}

Get-Content $EnvFile | ForEach-Object {
    if ($_.Trim() -match '^([^#=][^=]*)=(.*)$') {
        $name = $Matches[1].Trim()
        $value = $Matches[2].Trim() -replace '^["'']|["'']$', ''
        [Environment]::SetEnvironmentVariable($name, $value, "Process")
        Write-Host "Loaded $name"
    }
}