# Generates one ERD per layer from the dbt project (docs/erd/*.d2, and *.svg if d2 is installed).
# Prerequisites: pip install dbterd; d2 on PATH (optional, renders SVG); dbt environment loaded
# as usual, with a working connection for the dev target; all models built there, because the
# column types are read from Snowflake.
#
# dbterd reads target/manifest.json and target/catalog.json. dbt 2.x (Fusion) writes the catalog
# only when asked with --write-catalog, and dbt docs generate ignores that flag, so the script
# runs dbt compile --write-catalog instead. Without the catalog every column type would be "unknown".

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$dbtDir = Join-Path $root 'dbt'
$outDir = Join-Path $root 'docs\erd'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

# Relationships come from the relationships tests. Intermediate and analytics diagrams
# include their direct neighbours so the links to other layers are visible.
$layers = [ordered]@{
    'staging'         = @('wildcard:*.stg_*')
    'intermediate'    = @('wildcard:*.int_*', 'wildcard:*.stg_worldbank__indicator_definitions')
    'marts_core'      = @('wildcard:*.dim_*', 'wildcard:*.fct_*')
    'marts_analytics' = @('wildcard:*.mart_*', 'wildcard:*.dim_country', 'wildcard:*.dim_indicator')
}

# Re-read PATH from the registry: a terminal started before d2 was installed (for example
# inside an editor that was already open) still has the old PATH and would not find it.
$env:Path = @(
    $env:Path
    [Environment]::GetEnvironmentVariable('Path', 'Machine')
    [Environment]::GetEnvironmentVariable('Path', 'User')
) -join ';'

$hasD2 = [bool](Get-Command d2 -ErrorAction SilentlyContinue)
if (-not $hasD2) {
    Write-Warning 'd2 not found: only the .d2 files will be written. Install d2 and run again to get the SVGs.'
}

Push-Location $dbtDir
try {
    Remove-Item (Join-Path $dbtDir 'target\catalog.json') -ErrorAction SilentlyContinue
    dbt compile --target dev --write-catalog
    if ($LASTEXITCODE -ne 0) { throw 'dbt compile failed' }
    if (-not (Test-Path (Join-Path $dbtDir 'target\catalog.json'))) {
        throw 'dbt compile wrote no target/catalog.json, so the ERDs would have no column types'
    }

    foreach ($name in $layers.Keys) {
        $d2File = Join-Path $outDir "$name.d2"
        $cli = @('run', '-ad', 'target', '-t', 'd2', '-enf', 'model', '-o', $outDir, '-ofn', "$name.d2")
        foreach ($selector in $layers[$name]) { $cli += @('-s', $selector) }

        dbterd @cli
        if ($LASTEXITCODE -ne 0) { throw "dbterd failed for layer $name" }

        # dbterd writes the sql_table shape, which d2 deprecates in favour of sql-table.
        $d2Text = [IO.File]::ReadAllText($d2File) -replace 'shape: sql_table', 'shape: sql-table'
        [IO.File]::WriteAllText($d2File, $d2Text)

        if ($hasD2) {
            d2 $d2File (Join-Path $outDir "$name.svg")
            if ($LASTEXITCODE -ne 0) { throw "d2 failed for layer $name" }
        }
    }
}
finally {
    Pop-Location
}

$written = if ($hasD2) { '.d2 and .svg' } else { '.d2' }
Write-Host "ERDs ($written) written to $outDir for: $($layers.Keys -join ', ')"
