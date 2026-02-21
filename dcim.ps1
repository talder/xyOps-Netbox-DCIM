#requires -Version 7.0
# Copyright (c) 2026 Tim Alderweireldt. All rights reserved.
<#
xyOps NetBox DCIM Plugin (PowerShell 7) - v1.0.0
Uses PowerNetbox module for NetBox 4.5 API interactions.
Manages Sites, Devices, Racks, and Interfaces.

Prerequisites:
  Install-Module -Name PowerNetbox -Scope CurrentUser

I/O contract:
- Read one JSON object from STDIN (job), write progress/messages as JSON lines of the
  form: { "xy": 1, ... } to STDOUT.
- On success, emit: { "xy": 1, "code": 0, "data": {result}, "description": "..." }
- On error, emit:   { "xy": 1, "code": {nonzero}, "description": "..." } and exit 1.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Ensure UTF-8 encoding for proper special character handling
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

#region xyOps Output Functions
function Write-XY {
  param([hashtable]$Object)
  $payload = [ordered]@{ xy = 1 }
  foreach ($k in $Object.Keys) { $payload[$k] = $Object[$k] }
  [Console]::Out.WriteLine(($payload | ConvertTo-Json -Depth 20 -Compress))
  [Console]::Out.Flush()
}

function Write-XYProgress {
  param([double]$Value, [string]$Status)
  $o = @{ progress = [math]::Round($Value, 4) }
  if ($Status) { $o.status = $Status }
  Write-XY $o
}

function Write-XYSuccess {
  param($Data, [string]$Description)
  $o = @{ code = 0; data = $Data }
  if ($Description) { $o.description = $Description }
  Write-XY $o
}

function Write-XYError {
  param([int]$Code, [string]$Description)
  Write-XY @{ code = $Code; description = $Description }
}

function Read-JobFromStdin {
  $raw = [Console]::In.ReadToEnd()
  if ([string]::IsNullOrWhiteSpace($raw)) { throw 'No job JSON received on STDIN' }
  return $raw | ConvertFrom-Json -ErrorAction Stop
}
#endregion

#region Helper Functions
function Get-Param {
  param($Params, [string]$Name, $Default = $null)
  if ($null -eq $Params) { return $Default }
  if ($Params.PSObject.Properties.Name -contains $Name) {
    $val = $Params.$Name
    if ([string]::IsNullOrWhiteSpace($val)) { return $Default }
    return $val
  }
  return $Default
}

function Get-SafeProperty {
  param($Object, [string]$Property, $Default = '-')
  if ($null -eq $Object) { return $Default }
  if (-not ($Object.PSObject.Properties.Name -contains $Property)) { return $Default }
  $val = $Object.$Property
  if ($null -eq $val) { return $Default }
  return $val
}

function Get-SafeNestedProperty {
  param($Object, [string]$Property, [string]$NestedProperty, $Default = '-')
  if ($null -eq $Object) { return $Default }
  if (-not ($Object.PSObject.Properties.Name -contains $Property)) { return $Default }
  $nested = $Object.$Property
  if ($null -eq $nested) { return $Default }
  if (-not ($nested.PSObject.Properties.Name -contains $NestedProperty)) { return $Default }
  $val = $nested.$NestedProperty
  if ($null -eq $val) { return $Default }
  return $val
}

function Get-SafeResults {
  param($ApiResult)
  if ($null -eq $ApiResult) { 
    return @(), 0
  }
  $arr = @($ApiResult)
  $cnt = if ($arr.Count -gt 0) { $arr.Count } else { 0 }
  return $arr, $cnt
}

function Get-NestedValue {
  param($Object, [string]$Path)
  if (-not $Path -or ($Path.Trim() -eq '')) { return $Object }
  $cur = $Object
  foreach ($part in $Path.Split('.')) {
    if ($null -eq $cur) { return $null }
    if ($cur -is [System.Collections.IDictionary]) {
      if (-not $cur.Contains($part)) { return $null }
      $cur = $cur[$part]
    }
    else {
      if (-not ($cur.PSObject.Properties.Name -contains $part)) { return $null }
      $cur = $cur.$part
    }
  }
  return $cur
}

function Get-InputValue {
  # Resolves a field value from either manual input or previous job data
  param($Params, $JobInput, [string]$FieldId, [string]$SourceId = 'source', [string]$PathId = 'dataPath')
  $source = Get-Param $Params $SourceId 'field'
  if ($source -eq 'input') {
    if (-not $JobInput -or -not $JobInput.data) {
      throw 'No input data available from previous job'
    }
    $path = Get-Param $Params $PathId ''
    $val = Get-NestedValue $JobInput.data $path
    if ($null -eq $val) {
      $pathDesc = if ($path) { "at path '$path'" } else { 'in root' }
      throw "No data found $pathDesc in previous job output"
    }
    # If the value is an object, try to extract the specific field
    if ($val -is [PSCustomObject] -and $FieldId -and ($val.PSObject.Properties.Name -contains $FieldId)) {
      return $val.$FieldId
    }
    # Return as string
    if ($val -is [string]) { return $val }
    return $val
  }
  return Get-Param $Params $FieldId
}

function Export-ListData {
  param(
    [string]$Title,
    [array]$Headers,
    [array]$Rows,
    [string]$Caption,
    [string]$BaseName,
    [string]$Cwd
  )
  
  if ($Rows.Count -eq 0) { return }
  
  $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
  $outDir = if ($Cwd) { $Cwd } else { (Get-Location).Path }
  $files = @()
  
  # Generate CSV file
  $csvFileName = "${BaseName}_${timestamp}.csv"
  $csvPath = Join-Path $outDir $csvFileName
  $csvLines = @()
  
  $csvLines += ($Headers | ForEach-Object { 
    $val = "$_" -replace '"', '""'
    "`"$val`""
  }) -join ','
  
  foreach ($row in $Rows) {
    $csvLines += ($row | ForEach-Object {
      $val = if ($null -eq $_) { '' } else { "$_" -replace '"', '""' }
      "`"$val`""
    }) -join ','
  }
  
  $csvContent = $csvLines -join "`r`n"
  [System.IO.File]::WriteAllText($csvPath, $csvContent, [System.Text.UTF8Encoding]::new($true))
  $files += $csvFileName
  
  # Generate Markdown file
  $mdFileName = "${BaseName}_${timestamp}.md"
  $mdPath = Join-Path $outDir $mdFileName
  $mdLines = @()
  $mdLines += "# $Title"
  $mdLines += ""
  $mdLines += "Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
  $mdLines += ""
  
  $mdLines += '| ' + ($Headers -join ' | ') + ' |'
  $mdLines += '| ' + (($Headers | ForEach-Object { '---' }) -join ' | ') + ' |'
  
  foreach ($row in $Rows) {
    $escapedRow = $row | ForEach-Object {
      $val = if ($null -eq $_) { '-' } else { "$_" }
      $val -replace '\|', '\|'
    }
    $mdLines += '| ' + ($escapedRow -join ' | ') + ' |'
  }
  
  $mdLines += ""
  $mdLines += "*$Caption*"
  
  $mdContent = $mdLines -join "`n"
  [System.IO.File]::WriteAllText($mdPath, $mdContent, [System.Text.UTF8Encoding]::new($false))
  $files += $mdFileName
  
  Write-XY @{ files = $files }
}

function Resolve-NBColorName {
  param([string]$Hex)
  $map = @{
    'aa1409' = 'Dark Red';    'f44336' = 'Red';          'e91e63' = 'Pink'
    'ffe4e1' = 'Rose';        'ff66ff' = 'Fuchsia';      '9c27b0' = 'Purple'
    '673ab7' = 'Dark Purple'; '3f51b5' = 'Indigo';       '2196f3' = 'Blue'
    '03a9f4' = 'Light Blue';  '00bcd4' = 'Cyan';         '009688' = 'Teal'
    '00ffff' = 'Aqua';        '2f6a31' = 'Dark Green';   '4caf50' = 'Green'
    '8bc34a' = 'Light Green'; 'cddc39' = 'Lime';         'ffeb3b' = 'Yellow'
    'ffc107' = 'Amber';       'ff9800' = 'Orange';       'ff5722' = 'Dark Orange'
    '795548' = 'Brown';       'c0c0c0' = 'Light Grey';   '9e9e9e' = 'Grey'
    '607d8b' = 'Dark Grey';   '111111' = 'Black';        'ffffff' = 'White'
  }
  $hex = $Hex.ToLower()
  if ($map.ContainsKey($hex)) { return $map[$hex] }
  return "#$hex"
}

function Format-TagColorDisplay {
  param([string]$Hex)
  if (-not $Hex -or $Hex -eq '-') { return '-' }
  $hex = $Hex.ToLower()
  $name = Resolve-NBColorName $hex
  if ($name.StartsWith('#')) { return $name }
  return "$name (#$hex)"
}

function Format-TagColorLink {
  param([string]$Hex)
  if (-not $Hex -or $Hex -eq '-') { return '-' }
  $hex = $Hex.ToLower()
  return "<span style=`"display:inline-block;width:50px;height:16px;background-color:#$hex;border:1px solid rgba(0,0,0,0.15);border-radius:3px;vertical-align:middle;`"></span>"
}

function ConvertTo-HtmlSafe {
  param([string]$Text)
  if (-not $Text) { return '' }
  return $Text.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;')
}
#endregion

#region Object Resolvers
function Resolve-NBSite {
  param([string]$Value)
  
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  
  if ($Value -match '^\d+$') {
    return [int]$Value
  }
  
  $results, $count = Get-SafeResults (Get-NBDCIMSite -Name $Value -All)
  if ($count -eq 0) {
    $results, $count = Get-SafeResults (Get-NBDCIMSite -Slug $Value -All)
  }
  
  if ($count -eq 0) {
    throw "Site not found: '$Value'. Please use a valid site name, slug, or NetBox ID."
  }
  if ($count -gt 1) {
    $names = ($results | ForEach-Object { $_.name }) -join ', '
    throw "Multiple sites match '$Value': $names. Please be more specific or use NetBox ID."
  }
  
  return $results[0].id
}

function Resolve-NBDeviceType {
  param([string]$Value)
  
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  
  if ($Value -match '^\d+$') {
    return [int]$Value
  }
  
  $results, $count = Get-SafeResults (Get-NBDCIMDeviceType -Model $Value -All)
  
  if ($count -eq 0) {
    throw "Device type not found: '$Value'. Please use a valid model name or NetBox ID."
  }
  if ($count -gt 1) {
    $models = ($results | ForEach-Object { "$($_.model) ($(Get-SafeNestedProperty $_ 'manufacturer' 'name'))" }) -join ', '
    throw "Multiple device types match '$Value': $models. Please be more specific or use NetBox ID."
  }
  
  return $results[0].id
}

function Resolve-NBDeviceRole {
  param([string]$Value)
  
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  
  if ($Value -match '^\d+$') {
    return [int]$Value
  }
  
  $results, $count = Get-SafeResults (Get-NBDCIMDeviceRole -Name $Value -All)
  if ($count -eq 0) {
    $results, $count = Get-SafeResults (Get-NBDCIMDeviceRole -Slug $Value -All)
  }
  
  if ($count -eq 0) {
    throw "Device role not found: '$Value'. Please use a valid role name, slug, or NetBox ID."
  }
  if ($count -gt 1) {
    $names = ($results | ForEach-Object { $_.name }) -join ', '
    throw "Multiple device roles match '$Value': $names. Please be more specific or use NetBox ID."
  }
  
  return $results[0].id
}

function Resolve-NBDevice {
  param([string]$Value)
  
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  
  if ($Value -match '^\d+$') {
    return [int]$Value
  }
  
  $results, $count = Get-SafeResults (Get-NBDCIMDevice -Name $Value -All)
  
  if ($count -eq 0) {
    throw "Device not found: '$Value'. Please use a valid device name or NetBox ID."
  }
  if ($count -gt 1) {
    $names = ($results | ForEach-Object { "$($_.name) ($(Get-SafeNestedProperty $_ 'site' 'name'))" }) -join ', '
    throw "Multiple devices match '$Value': $names. Please be more specific or use NetBox ID."
  }
  
  return $results[0].id
}

function Resolve-NBRack {
  param([string]$Value, [int]$SiteId = 0)
  
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  
  if ($Value -match '^\d+$') {
    return [int]$Value
  }
  
  $filterParams = @{ Name = $Value }
  if ($SiteId -gt 0) { $filterParams.Site_Id = $SiteId }
  
  $results, $count = Get-SafeResults (Get-NBDCIMRack @filterParams -All)
  
  if ($count -eq 0) {
    throw "Rack not found: '$Value'. Please use a valid rack name or NetBox ID."
  }
  if ($count -gt 1) {
    $racks = ($results | ForEach-Object { "$($_.name) ($(Get-SafeNestedProperty $_ 'site' 'name'))" }) -join ', '
    throw "Multiple racks match '$Value': $racks. Please be more specific or use NetBox ID."
  }
  
  return $results[0].id
}

function Resolve-NBManufacturer {
  param([string]$Value)
  
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  
  if ($Value -match '^\d+$') {
    return [int]$Value
  }
  
  $results, $count = Get-SafeResults (Get-NBDCIMManufacturer -Name $Value -All)
  if ($count -eq 0) {
    $results, $count = Get-SafeResults (Get-NBDCIMManufacturer -Slug $Value -All)
  }
  
  if ($count -eq 0) {
    throw "Manufacturer not found: '$Value'. Please use a valid name, slug, or NetBox ID."
  }
  if ($count -gt 1) {
    $names = ($results | ForEach-Object { $_.name }) -join ', '
    throw "Multiple manufacturers match '$Value': $names. Please be more specific or use NetBox ID."
  }
  
  return $results[0].id
}

function Resolve-NBContactGroup {
  param([string]$Value)
  
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  
  if ($Value -match '^\d+$') {
    return [int]$Value
  }
  
  $response = Invoke-NetBoxAPI -Endpoint "tenancy/contact-groups/?name=$([uri]::EscapeDataString($Value))"
  $found = @($response.results)
  if ($found.Count -eq 0) {
    $response = Invoke-NetBoxAPI -Endpoint "tenancy/contact-groups/?slug=$([uri]::EscapeDataString($Value))"
    $found = @($response.results)
  }
  
  if ($found.Count -eq 0) {
    throw "Contact group not found: '$Value'. Please use a valid name, slug, or NetBox ID."
  }
  if ($found.Count -gt 1) {
    $names = ($found | ForEach-Object { $_.name }) -join ', '
    throw "Multiple contact groups match '$Value': $names. Please be more specific or use NetBox ID."
  }
  
  return $found[0].id
}

function Resolve-NBContactRole {
  param([string]$Value)
  
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  
  if ($Value -match '^\d+$') {
    return [int]$Value
  }
  
  $response = Invoke-NetBoxAPI -Endpoint "tenancy/contact-roles/?name=$([uri]::EscapeDataString($Value))"
  $found = @($response.results)
  if ($found.Count -eq 0) {
    $response = Invoke-NetBoxAPI -Endpoint "tenancy/contact-roles/?slug=$([uri]::EscapeDataString($Value))"
    $found = @($response.results)
  }
  
  if ($found.Count -eq 0) {
    throw "Contact role not found: '$Value'. Please use a valid name, slug, or NetBox ID."
  }
  if ($found.Count -gt 1) {
    $names = ($found | ForEach-Object { $_.name }) -join ', '
    throw "Multiple contact roles match '$Value': $names. Please be more specific or use NetBox ID."
  }
  
  return $found[0].id
}

function Resolve-NBContact {
  param([string]$Value)
  
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  
  if ($Value -match '^\d+$') {
    return [int]$Value
  }
  
  $response = Invoke-NetBoxAPI -Endpoint "tenancy/contacts/?name=$([uri]::EscapeDataString($Value))"
  $found = @($response.results)
  
  if ($found.Count -eq 0) {
    throw "Contact not found: '$Value'. Please use a valid name or NetBox ID."
  }
  if ($found.Count -gt 1) {
    $names = ($found | ForEach-Object { $_.name }) -join ', '
    throw "Multiple contacts match '$Value': $names. Please be more specific or use NetBox ID."
  }
  
  return $found[0].id
}

function Resolve-NBGeneric {
  param([string]$Value, [string]$Endpoint, [string]$Label)
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  if ($Value -match '^\d+$') { return [int]$Value }
  $response = Invoke-NetBoxAPI -Endpoint "${Endpoint}?name=$([uri]::EscapeDataString($Value))"
  $found = @($response.results)
  if ($found.Count -eq 0) {
    $response = Invoke-NetBoxAPI -Endpoint "${Endpoint}?slug=$([uri]::EscapeDataString($Value))"
    $found = @($response.results)
  }
  if ($found.Count -eq 0) { throw "$Label not found: '$Value'. Please use a valid name, slug, or NetBox ID." }
  if ($found.Count -gt 1) {
    $names = ($found | ForEach-Object { $_.name }) -join ', '
    throw "Multiple matches for '$Value': $names. Please be more specific or use NetBox ID."
  }
  return $found[0].id
}

#endregion

#region NetBox Connection
$script:NetBoxUrl = $null
$script:NetBoxToken = $null

function Invoke-NetBoxAPI {
  param(
    [string]$Endpoint,
    [string]$Method = 'GET',
    [hashtable]$Body = $null
  )
  
  if (-not $script:NetBoxUrl -or -not $script:NetBoxToken) {
    throw 'NetBox connection not established'
  }
  
  $uri = "$($script:NetBoxUrl)/api/$Endpoint"
  $headers = @{
    'Authorization' = "Token $($script:NetBoxToken)"
    'Content-Type' = 'application/json'
    'Accept' = 'application/json'
  }
  
  $invokeParams = @{
    Uri = $uri
    Method = $Method
    Headers = $headers
    ErrorAction = 'Stop'
  }
  
  if ($Body) {
    $invokeParams.Body = ($Body | ConvertTo-Json -Depth 10 -Compress)
  }
  
  try {
    $response = Invoke-RestMethod @invokeParams
    return $response
  }
  catch {
    throw "NetBox API call failed: $($_.Exception.Message)"
  }
}

function Connect-NetBox {
  param(
    [string]$Url,
    [string]$Token
  )
  
  $script:NetBoxUrl = $Url.TrimEnd('/')
  $script:NetBoxToken = $Token
  
  Write-XYProgress 0.1 'Loading PowerNetbox module...'
  
  $moduleLoaded = $false
  
  if (Get-Module -Name PowerNetbox) {
    Write-XYProgress 0.15 'PowerNetbox module already loaded'
    $moduleLoaded = $true
  }
  elseif (Get-Module -ListAvailable -Name PowerNetbox) {
    Write-XYProgress 0.15 'Importing PowerNetbox module...'
    try {
      Import-Module PowerNetbox -ErrorAction Stop
      $moduleLoaded = $true
    }
    catch {
      Write-XYProgress 0.15 'Failed to import installed module, will try reinstall...'
    }
  }
  
  if (-not $moduleLoaded) {
    Write-XYProgress 0.15 'PowerNetbox module not found, attempting to install...'
    try {
      Install-Module -Name PowerNetbox -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
      Write-XYProgress 0.18 'PowerNetbox module installed successfully'
      Import-Module PowerNetbox -ErrorAction Stop
    }
    catch {
      throw "PowerNetbox module not installed and auto-install failed. Please install manually:`n  Install-Module -Name PowerNetbox -Scope CurrentUser`n`nError: $($_.Exception.Message)"
    }
  }
  
  Write-XYProgress 0.2 'Connecting to NetBox...'
  
  $uri = [System.Uri]$Url
  $hostname = $uri.Host
  $port = if ($uri.IsDefaultPort) { if ($uri.Scheme -eq 'https') { 443 } else { 80 } } else { $uri.Port }
  $useHttps = $uri.Scheme -eq 'https'
  
  $secureToken = ConvertTo-SecureString -String $Token -AsPlainText -Force
  $credential = New-Object System.Management.Automation.PSCredential('api', $secureToken)
  
  $connectParams = @{
    Hostname = $hostname
    Credential = $credential
    Port = $port
  }
  
  if (-not $useHttps) {
    $connectParams.Scheme = 'http'
  }
  
  Connect-NBAPI @connectParams
  
  Write-XYProgress 0.3 'Connected to NetBox'
}
#endregion

#region Shared Detail Output
function Write-SiteDetails {
  param($result)
  Write-XY @{ 
    table = @{ 
      title = 'Site Details'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $result.id),
        @('Name', (Get-SafeProperty $result 'name')),
        @('Slug', (Get-SafeProperty $result 'slug')),
        @('Status', (Get-SafeNestedProperty $result 'status' 'label')),
        @('Region', (Get-SafeNestedProperty $result 'region' 'name')),
        @('Tenant', (Get-SafeNestedProperty $result 'tenant' 'name')),
        @('Description', (Get-SafeProperty $result 'description'))
      )
      caption = "Site $(Get-SafeProperty $result 'name')"
    } 
  }
}

function Write-DeviceDetails {
  param($result)
  Write-XY @{ 
    table = @{ 
      title = 'Device Details'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $result.id),
        @('Name', (Get-SafeProperty $result 'name')),
        @('Device Type', (Get-SafeNestedProperty $result 'device_type' 'display')),
        @('Role', (Get-SafeNestedProperty $result 'role' 'name')),
        @('Site', (Get-SafeNestedProperty $result 'site' 'name')),
        @('Rack', (Get-SafeNestedProperty $result 'rack' 'name')),
        @('Status', (Get-SafeNestedProperty $result 'status' 'label')),
        @('Serial', (Get-SafeProperty $result 'serial')),
        @('Primary IP', (Get-SafeNestedProperty $result 'primary_ip' 'address'))
      )
      caption = "Device $(Get-SafeProperty $result 'name')"
    } 
  }
}

function Write-RackDetails {
  param($result)
  Write-XY @{ 
    table = @{ 
      title = 'Rack Details'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $result.id),
        @('Name', (Get-SafeProperty $result 'name')),
        @('Site', (Get-SafeNestedProperty $result 'site' 'name')),
        @('Location', (Get-SafeNestedProperty $result 'location' 'name')),
        @('Height', "$(Get-SafeProperty $result 'u_height')U"),
        @('Status', (Get-SafeNestedProperty $result 'status' 'label')),
        @('Description', (Get-SafeProperty $result 'description'))
      )
      caption = "Rack $(Get-SafeProperty $result 'name')"
    } 
  }
}

function Write-InterfaceDetails {
  param($result)
  Write-XY @{ 
    table = @{ 
      title = 'Interface Details'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $result.id),
        @('Name', (Get-SafeProperty $result 'name')),
        @('Device', (Get-SafeNestedProperty $result 'device' 'name')),
        @('Type', (Get-SafeNestedProperty $result 'type' 'label')),
        @('Enabled', $(if ((Get-SafeProperty $result 'enabled' $false)) { 'Yes' } else { 'No' })),
        @('MAC Address', (Get-SafeProperty $result 'mac_address')),
        @('Description', (Get-SafeProperty $result 'description'))
      )
      caption = "Interface $(Get-SafeProperty $result 'name')"
    } 
  }
}
#endregion

#region Site Tools
function Invoke-ListSites {
  param($Params, [string]$Cwd)
  $filterParams = @{}
  $name = Get-Param $Params 'siteNameFilter'
  $status = Get-Param $Params 'siteStatusFilter'
  
  Write-XYProgress 0.4 'Fetching sites...'
  if ($name) { $filterParams.Name = $name }
  if ($status -and $status -ne 'all') { $filterParams.Status = $status }
  
  $results, $resultCount = Get-SafeResults (Get-NBDCIMSite @filterParams -All)
  
  $headers = @('ID', 'Name', 'Status', 'Region', 'Description')
  $rows = @()
  foreach ($site in $results) {
    $rows += ,@(
      $site.id,
      (Get-SafeProperty $site 'name'),
      (Get-SafeNestedProperty $site 'status' 'label'),
      (Get-SafeNestedProperty $site 'region' 'name'),
      (Get-SafeProperty $site 'description')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = 'Sites'
      header = $headers
      rows = $rows
      caption = "$resultCount site(s) found"
    } 
  }
  
  Export-ListData -Title 'NetBox Sites' -Headers $headers -Rows $rows `
    -Caption "$resultCount site(s) found" -BaseName 'netbox_sites' -Cwd $Cwd
  
  return @{ tool = 'listSites'; count = $resultCount; data = $results }
}

function Invoke-GetSiteById {
  param($Params)
  $id = Get-Param $Params 'siteId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  
  Write-XYProgress 0.4 "Fetching site $id..."
  $result = Get-NBDCIMSite -Id $id
  Write-SiteDetails $result
  
  return @{ tool = 'getSiteById'; data = $result }
}

function Invoke-GetSiteByName {
  param($Params)
  $name = Get-Param $Params 'siteName'
  if (-not $name) { throw 'Site name is required' }
  
  Write-XYProgress 0.4 "Searching for site '$name'..."
  $allSites, $total = Get-SafeResults (Get-NBDCIMSite -All)
  $found = @($allSites | Where-Object { $_.name -like "*$name*" })
  
  if ($found.Count -eq 0) {
    throw "No sites found with name containing '$name'."
  }
  if ($found.Count -eq 1) {
    Write-SiteDetails $found[0]
    return @{ tool = 'getSiteByName'; data = $found[0] }
  }
  
  $headers = @('ID', 'Name', 'Status', 'Region', 'Description')
  $rows = @()
  foreach ($site in $found) {
    $rows += ,@(
      $site.id,
      (Get-SafeProperty $site 'name'),
      (Get-SafeNestedProperty $site 'status' 'label'),
      (Get-SafeNestedProperty $site 'region' 'name'),
      (Get-SafeProperty $site 'description')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = "Sites matching name '$name'"
      header = $headers
      rows = $rows
      caption = "$($found.Count) site(s) found"
    } 
  }
  
  return @{ tool = 'getSiteByName'; count = $found.Count; data = $found }
}

function Invoke-GetSiteByDescription {
  param($Params)
  $description = Get-Param $Params 'siteDescription'
  if (-not $description) { throw 'Description is required' }
  
  Write-XYProgress 0.4 "Searching sites by description '$description'..."
  $allSites, $total = Get-SafeResults (Get-NBDCIMSite -All)
  $found = @($allSites | Where-Object { $_.description -like "*$description*" })
  
  if ($found.Count -eq 0) {
    throw "No sites found with description containing '$description'."
  }
  if ($found.Count -eq 1) {
    Write-SiteDetails $found[0]
    return @{ tool = 'getSiteByDescription'; data = $found[0] }
  }
  
  $headers = @('ID', 'Name', 'Status', 'Region', 'Description')
  $rows = @()
  foreach ($site in $found) {
    $rows += ,@(
      $site.id,
      (Get-SafeProperty $site 'name'),
      (Get-SafeNestedProperty $site 'status' 'label'),
      (Get-SafeNestedProperty $site 'region' 'name'),
      (Get-SafeProperty $site 'description')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = "Sites matching description '$description'"
      header = $headers
      rows = $rows
      caption = "$($found.Count) site(s) found"
    } 
  }
  
  return @{ tool = 'getSiteByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateSite {
  param($Params, $JobInput)
  $name = Get-InputValue $Params $JobInput 'newSiteName'
  if (-not $name) { throw 'Site Name is required' }
  
  Write-XYProgress 0.4 "Creating site $name..."
  $slug = Get-Param $Params 'newSiteSlug'
  if (-not $slug) { $slug = ($name -replace '\s+', '-').ToLower() }
  
  $createParams = @{ Name = $name; Slug = $slug }
  
  $status = Get-Param $Params 'newSiteStatus'
  $description = Get-Param $Params 'newSiteDescription'
  
  if ($status) { $createParams.Status = $status }
  if ($description) { $createParams.Description = $description }
  
  $result = New-NBDCIMSite @createParams
  
  Write-XY @{ 
    table = @{ 
      title = 'Site Created'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $result.id),
        @('Name', (Get-SafeProperty $result 'name')),
        @('Slug', (Get-SafeProperty $result 'slug')),
        @('Status', (Get-SafeNestedProperty $result 'status' 'label'))
      )
      caption = "Successfully created site $(Get-SafeProperty $result 'name')"
    } 
  }
  
  return @{ tool = 'createSite'; data = $result }
}

function Invoke-DeleteSite {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteSiteId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  
  Write-XYProgress 0.3 "Fetching site $id..."
  $existing = Get-NBDCIMSite -Id $id
  if (-not $existing) { throw "Site not found with ID: $id." }
  
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting site $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/sites/$id/" -Method 'DELETE'
  
  Write-XY @{ 
    table = @{ 
      title = 'Site Deleted'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $existing.id),
        @('Name', $label),
        @('Slug', (Get-SafeProperty $existing 'slug')),
        @('Description', (Get-SafeProperty $existing 'description'))
      )
      caption = "Successfully deleted site $label"
    } 
  }
  
  return @{ tool = 'deleteSite'; deleted = $true; data = $existing }
}
#endregion

#region Device Tools
function Invoke-ListDevices {
  param($Params, [string]$Cwd)
  $filterParams = @{}
  $name = Get-Param $Params 'deviceNameFilter'
  $site = Get-Param $Params 'deviceSiteFilter'
  $role = Get-Param $Params 'deviceRoleFilter'
  $status = Get-Param $Params 'deviceStatusFilter'
  
  Write-XYProgress 0.4 'Fetching devices...'
  if ($name) { $filterParams.Name = $name }
  if ($site) { $filterParams.Site = $site }
  if ($role) { $filterParams.Role = $role }
  if ($status -and $status -ne 'all') { $filterParams.Status = $status }
  
  $results, $resultCount = Get-SafeResults (Get-NBDCIMDevice @filterParams -All)
  
  $headers = @('ID', 'Name', 'Type', 'Role', 'Site', 'Status')
  $rows = @()
  foreach ($device in $results) {
    $rows += ,@(
      $device.id,
      (Get-SafeProperty $device 'name'),
      (Get-SafeNestedProperty $device 'device_type' 'display'),
      (Get-SafeNestedProperty $device 'role' 'name'),
      (Get-SafeNestedProperty $device 'site' 'name'),
      (Get-SafeNestedProperty $device 'status' 'label')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = 'Devices'
      header = $headers
      rows = $rows
      caption = "$resultCount device(s) found"
    } 
  }
  
  Export-ListData -Title 'NetBox Devices' -Headers $headers -Rows $rows `
    -Caption "$resultCount device(s) found" -BaseName 'netbox_devices' -Cwd $Cwd
  
  return @{ tool = 'listDevices'; count = $resultCount; data = $results }
}

function Invoke-GetDeviceById {
  param($Params)
  $id = Get-Param $Params 'deviceId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  
  Write-XYProgress 0.4 "Fetching device $id..."
  $result = Get-NBDCIMDevice -Id $id
  Write-DeviceDetails $result
  
  return @{ tool = 'getDeviceById'; data = $result }
}

function Invoke-GetDeviceByName {
  param($Params)
  $name = Get-Param $Params 'deviceName'
  if (-not $name) { throw 'Device name is required' }
  
  Write-XYProgress 0.4 "Searching for device '$name'..."
  $allDevices, $total = Get-SafeResults (Get-NBDCIMDevice -All)
  $found = @($allDevices | Where-Object { $_.name -like "*$name*" })
  
  if ($found.Count -eq 0) {
    throw "No devices found with name containing '$name'."
  }
  if ($found.Count -eq 1) {
    Write-DeviceDetails $found[0]
    return @{ tool = 'getDeviceByName'; data = $found[0] }
  }
  
  $headers = @('ID', 'Name', 'Type', 'Role', 'Site', 'Status')
  $rows = @()
  foreach ($device in $found) {
    $rows += ,@(
      $device.id,
      (Get-SafeProperty $device 'name'),
      (Get-SafeNestedProperty $device 'device_type' 'display'),
      (Get-SafeNestedProperty $device 'role' 'name'),
      (Get-SafeNestedProperty $device 'site' 'name'),
      (Get-SafeNestedProperty $device 'status' 'label')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = "Devices matching name '$name'"
      header = $headers
      rows = $rows
      caption = "$($found.Count) device(s) found"
    } 
  }
  
  return @{ tool = 'getDeviceByName'; count = $found.Count; data = $found }
}

function Invoke-GetDeviceByDescription {
  param($Params)
  $description = Get-Param $Params 'deviceDescription'
  if (-not $description) { throw 'Description is required' }
  
  Write-XYProgress 0.4 "Searching devices by description '$description'..."
  $allDevices, $total = Get-SafeResults (Get-NBDCIMDevice -All)
  $found = @($allDevices | Where-Object { 
    (Get-SafeProperty $_ 'description' '') -like "*$description*"
  })
  
  if ($found.Count -eq 0) {
    throw "No devices found with description containing '$description'."
  }
  if ($found.Count -eq 1) {
    Write-DeviceDetails $found[0]
    return @{ tool = 'getDeviceByDescription'; data = $found[0] }
  }
  
  $headers = @('ID', 'Name', 'Type', 'Role', 'Site', 'Status')
  $rows = @()
  foreach ($device in $found) {
    $rows += ,@(
      $device.id,
      (Get-SafeProperty $device 'name'),
      (Get-SafeNestedProperty $device 'device_type' 'display'),
      (Get-SafeNestedProperty $device 'role' 'name'),
      (Get-SafeNestedProperty $device 'site' 'name'),
      (Get-SafeNestedProperty $device 'status' 'label')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = "Devices matching description '$description'"
      header = $headers
      rows = $rows
      caption = "$($found.Count) device(s) found"
    } 
  }
  
  return @{ tool = 'getDeviceByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateDevice {
  param($Params, $JobInput)
  $name = Get-InputValue $Params $JobInput 'newDeviceName'
  $deviceTypeInput = Get-Param $Params 'newDeviceType'
  $roleInput = Get-Param $Params 'newDeviceRole'
  $siteInput = Get-Param $Params 'newDeviceSite'
  
  if (-not $name) { throw 'Device Name is required' }
  if (-not $deviceTypeInput) { throw 'Device Type is required' }
  if (-not $roleInput) { throw 'Role is required' }
  if (-not $siteInput) { throw 'Site is required' }
  
  Write-XYProgress 0.4 "Creating device $name..."
  
  # Resolve references by name or ID
  $deviceTypeId = Resolve-NBDeviceType -Value $deviceTypeInput
  $roleId = Resolve-NBDeviceRole -Value $roleInput
  $siteId = Resolve-NBSite -Value $siteInput
  
  $createParams = @{ 
    Name = $name
    Device_Type = $deviceTypeId
    Role = $roleId
    Site = $siteId
  }
  
  $status = Get-Param $Params 'newDeviceStatus'
  $serial = Get-Param $Params 'newDeviceSerial'
  
  if ($status) { $createParams.Status = $status }
  if ($serial) { $createParams.Serial = $serial }
  
  $result = New-NBDCIMDevice @createParams
  
  Write-XY @{ 
    table = @{ 
      title = 'Device Created'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $result.id),
        @('Name', (Get-SafeProperty $result 'name')),
        @('Status', (Get-SafeNestedProperty $result 'status' 'label'))
      )
      caption = "Successfully created device $(Get-SafeProperty $result 'name')"
    } 
  }
  
  return @{ tool = 'createDevice'; data = $result }
}

function Invoke-DeleteDevice {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteDeviceId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  
  Write-XYProgress 0.3 "Fetching device $id..."
  $existing = Get-NBDCIMDevice -Id $id
  if (-not $existing) { throw "Device not found with ID: $id." }
  
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting device $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/devices/$id/" -Method 'DELETE'
  
  Write-XY @{ 
    table = @{ 
      title = 'Device Deleted'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $existing.id),
        @('Name', $label),
        @('Device Type', (Get-SafeNestedProperty $existing 'device_type' 'display')),
        @('Site', (Get-SafeNestedProperty $existing 'site' 'name'))
      )
      caption = "Successfully deleted device $label"
    } 
  }
  
  return @{ tool = 'deleteDevice'; deleted = $true; data = $existing }
}
#endregion

#region Rack Tools
function Invoke-ListRacks {
  param($Params, [string]$Cwd)
  $filterParams = @{}
  $name = Get-Param $Params 'rackNameFilter'
  $site = Get-Param $Params 'rackSiteFilter'
  
  Write-XYProgress 0.4 'Fetching racks...'
  if ($name) { $filterParams.Name = $name }
  if ($site) { $filterParams.Site = $site }
  
  $results, $resultCount = Get-SafeResults (Get-NBDCIMRack @filterParams -All)
  
  $headers = @('ID', 'Name', 'Site', 'Location', 'Height', 'Status')
  $rows = @()
  foreach ($rack in $results) {
    $rows += ,@(
      $rack.id,
      (Get-SafeProperty $rack 'name'),
      (Get-SafeNestedProperty $rack 'site' 'name'),
      (Get-SafeNestedProperty $rack 'location' 'name'),
      (Get-SafeProperty $rack 'u_height'),
      (Get-SafeNestedProperty $rack 'status' 'label')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = 'Racks'
      header = $headers
      rows = $rows
      caption = "$resultCount rack(s) found"
    } 
  }
  
  Export-ListData -Title 'NetBox Racks' -Headers $headers -Rows $rows `
    -Caption "$resultCount rack(s) found" -BaseName 'netbox_racks' -Cwd $Cwd
  
  return @{ tool = 'listRacks'; count = $resultCount; data = $results }
}

function Invoke-GetRackById {
  param($Params)
  $id = Get-Param $Params 'rackId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  
  Write-XYProgress 0.4 "Fetching rack $id..."
  $result = Get-NBDCIMRack -Id $id
  Write-RackDetails $result
  
  return @{ tool = 'getRackById'; data = $result }
}

function Invoke-GetRackByName {
  param($Params)
  $name = Get-Param $Params 'rackName'
  if (-not $name) { throw 'Rack name is required' }
  
  Write-XYProgress 0.4 "Searching for rack '$name'..."
  $allRacks, $total = Get-SafeResults (Get-NBDCIMRack -All)
  $found = @($allRacks | Where-Object { $_.name -like "*$name*" })
  
  if ($found.Count -eq 0) {
    throw "No racks found with name containing '$name'."
  }
  if ($found.Count -eq 1) {
    Write-RackDetails $found[0]
    return @{ tool = 'getRackByName'; data = $found[0] }
  }
  
  $headers = @('ID', 'Name', 'Site', 'Location', 'Height', 'Status')
  $rows = @()
  foreach ($rack in $found) {
    $rows += ,@(
      $rack.id,
      (Get-SafeProperty $rack 'name'),
      (Get-SafeNestedProperty $rack 'site' 'name'),
      (Get-SafeNestedProperty $rack 'location' 'name'),
      (Get-SafeProperty $rack 'u_height'),
      (Get-SafeNestedProperty $rack 'status' 'label')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = "Racks matching name '$name'"
      header = $headers
      rows = $rows
      caption = "$($found.Count) rack(s) found"
    } 
  }
  
  return @{ tool = 'getRackByName'; count = $found.Count; data = $found }
}

function Invoke-GetRackByDescription {
  param($Params)
  $description = Get-Param $Params 'rackDescription'
  if (-not $description) { throw 'Description is required' }
  
  Write-XYProgress 0.4 "Searching racks by description '$description'..."
  $allRacks, $total = Get-SafeResults (Get-NBDCIMRack -All)
  $found = @($allRacks | Where-Object { 
    (Get-SafeProperty $_ 'description' '') -like "*$description*"
  })
  
  if ($found.Count -eq 0) {
    throw "No racks found with description containing '$description'."
  }
  if ($found.Count -eq 1) {
    Write-RackDetails $found[0]
    return @{ tool = 'getRackByDescription'; data = $found[0] }
  }
  
  $headers = @('ID', 'Name', 'Site', 'Location', 'Height', 'Status')
  $rows = @()
  foreach ($rack in $found) {
    $rows += ,@(
      $rack.id,
      (Get-SafeProperty $rack 'name'),
      (Get-SafeNestedProperty $rack 'site' 'name'),
      (Get-SafeNestedProperty $rack 'location' 'name'),
      (Get-SafeProperty $rack 'u_height'),
      (Get-SafeNestedProperty $rack 'status' 'label')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = "Racks matching description '$description'"
      header = $headers
      rows = $rows
      caption = "$($found.Count) rack(s) found"
    } 
  }
  
  return @{ tool = 'getRackByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateRack {
  param($Params, $JobInput)
  $name = Get-InputValue $Params $JobInput 'newRackName'
  $siteInput = Get-Param $Params 'newRackSite'
  
  if (-not $name) { throw 'Rack Name is required' }
  if (-not $siteInput) { throw 'Site is required' }
  
  Write-XYProgress 0.4 "Creating rack $name..."
  
  $siteId = Resolve-NBSite -Value $siteInput
  
  $createParams = @{ Name = $name; Site = $siteId }
  
  $status = Get-Param $Params 'newRackStatus'
  $height = Get-Param $Params 'newRackHeight'
  $width = Get-Param $Params 'newRackWidth'
  $description = Get-Param $Params 'newRackDescription'
  
  if ($status) { $createParams.Status = $status }
  if ($height) { $createParams.U_Height = $height }
  if ($width) { $createParams.Width = $width }
  if ($description) { $createParams.Description = $description }
  
  $result = New-NBDCIMRack @createParams
  
  Write-XY @{ 
    table = @{ 
      title = 'Rack Created'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $result.id),
        @('Name', (Get-SafeProperty $result 'name')),
        @('Height', "$(Get-SafeProperty $result 'u_height')U"),
        @('Status', (Get-SafeNestedProperty $result 'status' 'label'))
      )
      caption = "Successfully created rack $(Get-SafeProperty $result 'name')"
    } 
  }
  
  return @{ tool = 'createRack'; data = $result }
}

function Invoke-DeleteRack {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteRackId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  
  Write-XYProgress 0.3 "Fetching rack $id..."
  $existing = Get-NBDCIMRack -Id $id
  if (-not $existing) { throw "Rack not found with ID: $id." }
  
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting rack $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/racks/$id/" -Method 'DELETE'
  
  Write-XY @{ 
    table = @{ 
      title = 'Rack Deleted'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $existing.id),
        @('Name', $label),
        @('Site', (Get-SafeNestedProperty $existing 'site' 'name')),
        @('Height', "$(Get-SafeProperty $existing 'u_height')U")
      )
      caption = "Successfully deleted rack $label"
    } 
  }
  
  return @{ tool = 'deleteRack'; deleted = $true; data = $existing }
}
#endregion

#region Interface Tools
function Invoke-ListInterfaces {
  param($Params, [string]$Cwd)
  $filterParams = @{}
  $device = Get-Param $Params 'interfaceDeviceFilter'
  $name = Get-Param $Params 'interfaceNameFilter'
  $type = Get-Param $Params 'interfaceTypeFilter'
  
  Write-XYProgress 0.4 'Fetching interfaces...'
  if ($device) {
    $deviceId = Resolve-NBDevice -Value $device
    $filterParams.Device_Id = $deviceId
  }
  if ($name) { $filterParams.Name = $name }
  if ($type) { $filterParams.Type = $type }
  
  $results, $resultCount = Get-SafeResults (Get-NBDCIMInterface @filterParams -All)
  
  $headers = @('ID', 'Name', 'Device', 'Type', 'Enabled', 'Description')
  $rows = @()
  foreach ($iface in $results) {
    $rows += ,@(
      $iface.id,
      (Get-SafeProperty $iface 'name'),
      (Get-SafeNestedProperty $iface 'device' 'name'),
      (Get-SafeNestedProperty $iface 'type' 'label'),
      $(if ((Get-SafeProperty $iface 'enabled' $false)) { 'Yes' } else { 'No' }),
      (Get-SafeProperty $iface 'description')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = 'Interfaces'
      header = $headers
      rows = $rows
      caption = "$resultCount interface(s) found"
    } 
  }
  
  Export-ListData -Title 'NetBox Interfaces' -Headers $headers -Rows $rows `
    -Caption "$resultCount interface(s) found" -BaseName 'netbox_interfaces' -Cwd $Cwd
  
  return @{ tool = 'listInterfaces'; count = $resultCount; data = $results }
}

function Invoke-GetInterfaceById {
  param($Params)
  $id = Get-Param $Params 'interfaceId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  
  Write-XYProgress 0.4 "Fetching interface $id..."
  $result = Get-NBDCIMInterface -Id $id
  Write-InterfaceDetails $result
  
  return @{ tool = 'getInterfaceById'; data = $result }
}

function Invoke-GetInterfaceByName {
  param($Params)
  $deviceInput = Get-Param $Params 'interfaceDevice'
  $name = Get-Param $Params 'interfaceName'
  if (-not $deviceInput) { throw 'Device is required to search interfaces by name' }
  if (-not $name) { throw 'Interface name is required' }
  
  Write-XYProgress 0.4 "Searching for interface '$name'..."
  $deviceId = Resolve-NBDevice -Value $deviceInput
  
  $results, $count = Get-SafeResults (Get-NBDCIMInterface -Device_Id $deviceId -Name $name -All)
  
  if ($count -eq 0) {
    # Try partial match
    $allIfaces, $total = Get-SafeResults (Get-NBDCIMInterface -Device_Id $deviceId -All)
    $found = @($allIfaces | Where-Object { $_.name -like "*$name*" })
    
    if ($found.Count -eq 0) {
      throw "No interfaces found with name containing '$name' on this device."
    }
    $results = $found
    $count = $found.Count
  }
  
  if ($count -eq 1) {
    Write-InterfaceDetails $results[0]
    return @{ tool = 'getInterfaceByName'; data = $results[0] }
  }
  
  $headers = @('ID', 'Name', 'Device', 'Type', 'Enabled', 'Description')
  $rows = @()
  foreach ($iface in $results) {
    $rows += ,@(
      $iface.id,
      (Get-SafeProperty $iface 'name'),
      (Get-SafeNestedProperty $iface 'device' 'name'),
      (Get-SafeNestedProperty $iface 'type' 'label'),
      $(if ((Get-SafeProperty $iface 'enabled' $false)) { 'Yes' } else { 'No' }),
      (Get-SafeProperty $iface 'description')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = "Interfaces matching name '$name'"
      header = $headers
      rows = $rows
      caption = "$count interface(s) found"
    } 
  }
  
  return @{ tool = 'getInterfaceByName'; count = $count; data = $results }
}

function Invoke-GetInterfaceByDescription {
  param($Params)
  $description = Get-Param $Params 'interfaceDescription'
  if (-not $description) { throw 'Description is required' }
  
  Write-XYProgress 0.4 "Searching interfaces by description '$description'..."
  $allInterfaces, $total = Get-SafeResults (Get-NBDCIMInterface -All)
  $found = @($allInterfaces | Where-Object { 
    (Get-SafeProperty $_ 'description' '') -like "*$description*"
  })
  
  if ($found.Count -eq 0) {
    throw "No interfaces found with description containing '$description'."
  }
  if ($found.Count -eq 1) {
    Write-InterfaceDetails $found[0]
    return @{ tool = 'getInterfaceByDescription'; data = $found[0] }
  }
  
  $headers = @('ID', 'Name', 'Device', 'Type', 'Enabled', 'Description')
  $rows = @()
  foreach ($iface in $found) {
    $rows += ,@(
      $iface.id,
      (Get-SafeProperty $iface 'name'),
      (Get-SafeNestedProperty $iface 'device' 'name'),
      (Get-SafeNestedProperty $iface 'type' 'label'),
      $(if ((Get-SafeProperty $iface 'enabled' $false)) { 'Yes' } else { 'No' }),
      (Get-SafeProperty $iface 'description')
    )
  }
  
  Write-XY @{ 
    table = @{ 
      title = "Interfaces matching description '$description'"
      header = $headers
      rows = $rows
      caption = "$($found.Count) interface(s) found"
    } 
  }
  
  return @{ tool = 'getInterfaceByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateInterface {
  param($Params, $JobInput)
  $name = Get-InputValue $Params $JobInput 'newInterfaceName'
  $deviceInput = Get-Param $Params 'newInterfaceDevice'
  $type = Get-Param $Params 'newInterfaceType'
  
  if (-not $name) { throw 'Interface Name is required' }
  if (-not $deviceInput) { throw 'Device is required' }
  if (-not $type) { throw 'Interface Type is required' }
  
  Write-XYProgress 0.4 "Creating interface $name..."
  
  $deviceId = Resolve-NBDevice -Value $deviceInput
  
  $body = @{
    device = $deviceId
    name = $name
    type = $type
  }
  
  $description = Get-Param $Params 'newInterfaceDescription'
  if ($description) { $body.description = $description }
  
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/interfaces/' -Method 'POST' -Body $body
  
  Write-XY @{ 
    table = @{ 
      title = 'Interface Created'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $result.id),
        @('Name', (Get-SafeProperty $result 'name')),
        @('Device', (Get-SafeNestedProperty $result 'device' 'name')),
        @('Type', (Get-SafeNestedProperty $result 'type' 'label'))
      )
      caption = "Successfully created interface $(Get-SafeProperty $result 'name')"
    } 
  }
  
  return @{ tool = 'createInterface'; data = $result }
}

function Invoke-DeleteInterface {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteInterfaceId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  
  Write-XYProgress 0.3 "Fetching interface $id..."
  $existing = Get-NBDCIMInterface -Id $id
  if (-not $existing) { throw "Interface not found with ID: $id." }
  
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting interface $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/interfaces/$id/" -Method 'DELETE'
  
  Write-XY @{ 
    table = @{ 
      title = 'Interface Deleted'
      header = @('Property', 'Value')
      rows = @(
        @('ID', $existing.id),
        @('Name', $label),
        @('Device', (Get-SafeNestedProperty $existing 'device' 'name')),
        @('Type', (Get-SafeNestedProperty $existing 'type' 'label'))
      )
      caption = "Successfully deleted interface $label"
    } 
  }
  
  return @{ tool = 'deleteInterface'; deleted = $true; data = $existing }
}
#endregion

#region Manufacturer Tools
function Invoke-ListManufacturers {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching manufacturers...'
  $filterParams = @{}
  $name = Get-Param $Params 'manufacturerNameFilter'
  if ($name) { $filterParams.Name = $name }
  
  $results, $resultCount = Get-SafeResults (Get-NBDCIMManufacturer @filterParams -All)
  
  $headers = @('ID', 'Name', 'Slug', 'Description')
  $rows = @()
  foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeProperty $item 'description'))
  }
  
  Write-XY @{ table = @{ title = 'Manufacturers'; header = $headers; rows = $rows; caption = "$resultCount manufacturer(s) found" } }
  Export-ListData -Title 'NetBox Manufacturers' -Headers $headers -Rows $rows -Caption "$resultCount manufacturer(s) found" -BaseName 'netbox_manufacturers' -Cwd $Cwd
  return @{ tool = 'listManufacturers'; count = $resultCount; data = $results }
}

function Invoke-GetManufacturerById {
  param($Params)
  $id = Get-Param $Params 'manufacturerId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching manufacturer $id..."
  $result = Get-NBDCIMManufacturer -Id $id
  Write-XY @{ table = @{ title = 'Manufacturer Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Manufacturer $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'getManufacturerById'; data = $result }
}

function Invoke-GetManufacturerByName {
  param($Params)
  $name = Get-Param $Params 'manufacturerName'
  if (-not $name) { throw 'Manufacturer Name is required' }
  Write-XYProgress 0.4 "Searching manufacturers for '$name'..."
  $results, $count = Get-SafeResults (Get-NBDCIMManufacturer -All)
  $found = @($results | Where-Object { $_.name -like "*$name*" })
  if ($found.Count -eq 0) { throw "No manufacturers found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'Manufacturer Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Slug', (Get-SafeProperty $found[0] 'slug')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "Manufacturer $(Get-SafeProperty $found[0] 'name')" } }
    return @{ tool = 'getManufacturerByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Slug', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Manufacturers matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) manufacturer(s) found" } }
  return @{ tool = 'getManufacturerByName'; count = $found.Count; data = $found }
}

function Invoke-GetManufacturerByDescription {
  param($Params)
  $description = Get-Param $Params 'manufacturerDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching manufacturers by description..."
  $results, $count = Get-SafeResults (Get-NBDCIMManufacturer -All)
  $found = @($results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No manufacturers found with description matching '$description'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'Manufacturer Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "Manufacturer $(Get-SafeProperty $found[0] 'name')" } }
    return @{ tool = 'getManufacturerByDescription'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Manufacturers matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) manufacturer(s) found" } }
  return @{ tool = 'getManufacturerByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateManufacturer {
  param($Params, $JobInput)
  $name = Get-InputValue $Params $JobInput 'newManufacturerName'
  if (-not $name) { throw 'Manufacturer Name is required' }
  Write-XYProgress 0.4 "Creating manufacturer $name..."
  $slug = Get-Param $Params 'newManufacturerSlug'
  if (-not $slug) { $slug = ($name -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body = @{ name = $name; slug = $slug }
  $desc = Get-Param $Params 'newManufacturerDescription'
  if ($desc) { $body.description = $desc }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/manufacturers/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Manufacturer Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug'))); caption = "Successfully created manufacturer $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'createManufacturer'; data = $result }
}

function Invoke-DeleteManufacturer {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteManufacturerId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching manufacturer $id..."
  $existing = Get-NBDCIMManufacturer -Id $id
  if (-not $existing) { throw "Manufacturer not found with ID: $id." }
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting manufacturer $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/manufacturers/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Manufacturer Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted manufacturer $label" } }
  return @{ tool = 'deleteManufacturer'; deleted = $true; data = $existing }
}
#endregion

#region Device Type Tools
function Invoke-ListDeviceTypes {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching device types...'
  $filterParams = @{}
  $model = Get-Param $Params 'deviceTypeModelFilter'
  $manufacturer = Get-Param $Params 'deviceTypeManufacturerFilter'
  if ($model) { $filterParams.Model = $model }
  if ($manufacturer) { $filterParams.Manufacturer = $manufacturer }
  $results, $resultCount = Get-SafeResults (Get-NBDCIMDeviceType @filterParams -All)
  $headers = @('ID', 'Manufacturer', 'Model', 'Slug', 'Height (U)')
  $rows = @()
  foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeNestedProperty $item 'manufacturer' 'name'), (Get-SafeProperty $item 'model'), (Get-SafeProperty $item 'slug'), (Get-SafeProperty $item 'u_height'))
  }
  Write-XY @{ table = @{ title = 'Device Types'; header = $headers; rows = $rows; caption = "$resultCount device type(s) found" } }
  Export-ListData -Title 'NetBox Device Types' -Headers $headers -Rows $rows -Caption "$resultCount device type(s) found" -BaseName 'netbox_device_types' -Cwd $Cwd
  return @{ tool = 'listDeviceTypes'; count = $resultCount; data = $results }
}

function Invoke-GetDeviceTypeById {
  param($Params)
  $id = Get-Param $Params 'deviceTypeId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching device type $id..."
  $result = Get-NBDCIMDeviceType -Id $id
  Write-XY @{ table = @{ title = 'Device Type Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Manufacturer', (Get-SafeNestedProperty $result 'manufacturer' 'name')), @('Model', (Get-SafeProperty $result 'model')), @('Slug', (Get-SafeProperty $result 'slug')), @('Part Number', (Get-SafeProperty $result 'part_number')), @('Height (U)', (Get-SafeProperty $result 'u_height')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Device Type $(Get-SafeProperty $result 'model')" } }
  return @{ tool = 'getDeviceTypeById'; data = $result }
}

function Invoke-GetDeviceTypeByModel {
  param($Params)
  $model = Get-Param $Params 'deviceTypeModel'
  if (-not $model) { throw 'Model name is required' }
  Write-XYProgress 0.4 "Searching device types for '$model'..."
  $results, $count = Get-SafeResults (Get-NBDCIMDeviceType -All)
  $found = @($results | Where-Object { $_.model -like "*$model*" })
  if ($found.Count -eq 0) { throw "No device types found matching model '$model'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'Device Type Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Manufacturer', (Get-SafeNestedProperty $found[0] 'manufacturer' 'name')), @('Model', (Get-SafeProperty $found[0] 'model')), @('Height (U)', (Get-SafeProperty $found[0] 'u_height'))); caption = "Device Type $(Get-SafeProperty $found[0] 'model')" } }
    return @{ tool = 'getDeviceTypeByModel'; data = $found[0] }
  }
  $headers = @('ID', 'Manufacturer', 'Model', 'Height (U)')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeNestedProperty $item 'manufacturer' 'name'), (Get-SafeProperty $item 'model'), (Get-SafeProperty $item 'u_height')) }
  Write-XY @{ table = @{ title = "Device Types matching '$model'"; header = $headers; rows = $rows; caption = "$($found.Count) device type(s) found" } }
  return @{ tool = 'getDeviceTypeByModel'; count = $found.Count; data = $found }
}

function Invoke-GetDeviceTypeByDescription {
  param($Params)
  $description = Get-Param $Params 'deviceTypeDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching device types by description..."
  $results, $count = Get-SafeResults (Get-NBDCIMDeviceType -All)
  $found = @($results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No device types found with description matching '$description'." }
  $headers = @('ID', 'Manufacturer', 'Model', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeNestedProperty $item 'manufacturer' 'name'), (Get-SafeProperty $item 'model'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Device Types matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) device type(s) found" } }
  return @{ tool = 'getDeviceTypeByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateDeviceType {
  param($Params, $JobInput)
  $model = Get-InputValue $Params $JobInput 'newDeviceTypeModel'
  $manufacturerInput = Get-Param $Params 'newDeviceTypeManufacturer'
  if (-not $model) { throw 'Model is required' }
  if (-not $manufacturerInput) { throw 'Manufacturer is required' }
  Write-XYProgress 0.4 "Creating device type $model..."
  $manufacturerId = Resolve-NBManufacturer -Value $manufacturerInput
  $slug = Get-Param $Params 'newDeviceTypeSlug'
  if (-not $slug) { $slug = ($model -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body = @{ manufacturer = $manufacturerId; model = $model; slug = $slug }
  $partNumber = Get-Param $Params 'newDeviceTypePartNumber'
  $height = Get-Param $Params 'newDeviceTypeHeight'
  $desc = Get-Param $Params 'newDeviceTypeDescription'
  if ($partNumber) { $body.part_number = $partNumber }
  if ($height) { $body.u_height = [int]$height }
  if ($desc) { $body.description = $desc }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/device-types/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Device Type Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Model', (Get-SafeProperty $result 'model')), @('Manufacturer', (Get-SafeNestedProperty $result 'manufacturer' 'name'))); caption = "Successfully created device type $(Get-SafeProperty $result 'model')" } }
  return @{ tool = 'createDeviceType'; data = $result }
}

function Invoke-DeleteDeviceType {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteDeviceTypeId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching device type $id..."
  $existing = Get-NBDCIMDeviceType -Id $id
  if (-not $existing) { throw "Device type not found with ID: $id." }
  $label = Get-SafeProperty $existing 'model'
  Write-XYProgress 0.6 "Deleting device type $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/device-types/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Device Type Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Model', $label), @('Manufacturer', (Get-SafeNestedProperty $existing 'manufacturer' 'name'))); caption = "Successfully deleted device type $label" } }
  return @{ tool = 'deleteDeviceType'; deleted = $true; data = $existing }
}
#endregion

#region Platform Tools
function Invoke-ListPlatforms {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching platforms...'
  $filterParams = @{}
  $name = Get-Param $Params 'platformNameFilter'
  $manufacturer = Get-Param $Params 'platformManufacturerFilter'
  if ($name) { $filterParams.Name = $name }
  if ($manufacturer) { $filterParams.Manufacturer = $manufacturer }
  $results, $resultCount = Get-SafeResults (Get-NBDCIMPlatform @filterParams -All)
  $headers = @('ID', 'Name', 'Slug', 'Manufacturer', 'Description')
  $rows = @()
  foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeNestedProperty $item 'manufacturer' 'name'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Platforms'; header = $headers; rows = $rows; caption = "$resultCount platform(s) found" } }
  Export-ListData -Title 'NetBox Platforms' -Headers $headers -Rows $rows -Caption "$resultCount platform(s) found" -BaseName 'netbox_platforms' -Cwd $Cwd
  return @{ tool = 'listPlatforms'; count = $resultCount; data = $results }
}

function Invoke-GetPlatformById {
  param($Params)
  $id = Get-Param $Params 'platformId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching platform $id..."
  $result = Get-NBDCIMPlatform -Id $id
  Write-XY @{ table = @{ title = 'Platform Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Manufacturer', (Get-SafeNestedProperty $result 'manufacturer' 'name')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Platform $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'getPlatformById'; data = $result }
}

function Invoke-GetPlatformByName {
  param($Params)
  $name = Get-Param $Params 'platformName'
  if (-not $name) { throw 'Platform Name is required' }
  Write-XYProgress 0.4 "Searching platforms for '$name'..."
  $results, $count = Get-SafeResults (Get-NBDCIMPlatform -All)
  $found = @($results | Where-Object { $_.name -like "*$name*" })
  if ($found.Count -eq 0) { throw "No platforms found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'Platform Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Slug', (Get-SafeProperty $found[0] 'slug')), @('Manufacturer', (Get-SafeNestedProperty $found[0] 'manufacturer' 'name'))); caption = "Platform $(Get-SafeProperty $found[0] 'name')" } }
    return @{ tool = 'getPlatformByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Slug', 'Manufacturer')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeNestedProperty $item 'manufacturer' 'name')) }
  Write-XY @{ table = @{ title = "Platforms matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) platform(s) found" } }
  return @{ tool = 'getPlatformByName'; count = $found.Count; data = $found }
}

function Invoke-GetPlatformByDescription {
  param($Params)
  $description = Get-Param $Params 'platformDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching platforms by description..."
  $results, $count = Get-SafeResults (Get-NBDCIMPlatform -All)
  $found = @($results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No platforms found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Manufacturer', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'manufacturer' 'name'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Platforms matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) platform(s) found" } }
  return @{ tool = 'getPlatformByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreatePlatform {
  param($Params, $JobInput)
  $name = Get-InputValue $Params $JobInput 'newPlatformName'
  if (-not $name) { throw 'Platform Name is required' }
  Write-XYProgress 0.4 "Creating platform $name..."
  $slug = Get-Param $Params 'newPlatformSlug'
  if (-not $slug) { $slug = ($name -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body = @{ name = $name; slug = $slug }
  $manufacturerInput = Get-Param $Params 'newPlatformManufacturer'
  if ($manufacturerInput) { $body.manufacturer = Resolve-NBManufacturer -Value $manufacturerInput }
  $desc = Get-Param $Params 'newPlatformDescription'
  if ($desc) { $body.description = $desc }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/platforms/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Platform Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug'))); caption = "Successfully created platform $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'createPlatform'; data = $result }
}

function Invoke-DeletePlatform {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deletePlatformId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching platform $id..."
  $existing = Get-NBDCIMPlatform -Id $id
  if (-not $existing) { throw "Platform not found with ID: $id." }
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting platform $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/platforms/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Platform Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted platform $label" } }
  return @{ tool = 'deletePlatform'; deleted = $true; data = $existing }
}
#endregion

#region Contact Tools
function Invoke-ListContacts {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching contacts...'
  $queryParts = @()
  $name = Get-Param $Params 'contactNameFilter'
  $group = Get-Param $Params 'contactGroupFilter'
  if ($name) { $queryParts += "name=$([uri]::EscapeDataString($name))" }
  if ($group) { $queryParts += "group=$([uri]::EscapeDataString($group))" }
  $endpoint = 'tenancy/contacts/'
  if ($queryParts.Count -gt 0) { $endpoint += '?' + ($queryParts -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results)
  $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Title', 'Email', 'Phone', 'Group')
  $rows = @()
  foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'title'), (Get-SafeProperty $item 'email'), (Get-SafeProperty $item 'phone'), (Get-SafeNestedProperty $item 'group' 'name'))
  }
  Write-XY @{ table = @{ title = 'Contacts'; header = $headers; rows = $rows; caption = "$resultCount contact(s) found" } }
  Export-ListData -Title 'NetBox Contacts' -Headers $headers -Rows $rows -Caption "$resultCount contact(s) found" -BaseName 'netbox_contacts' -Cwd $Cwd
  return @{ tool = 'listContacts'; count = $resultCount; data = $results }
}

function Invoke-GetContactById {
  param($Params)
  $id = Get-Param $Params 'contactId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching contact $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "tenancy/contacts/$id/")
  Write-XY @{ table = @{ title = 'Contact Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Title', (Get-SafeProperty $result 'title')), @('Email', (Get-SafeProperty $result 'email')), @('Phone', (Get-SafeProperty $result 'phone')), @('Group', (Get-SafeNestedProperty $result 'group' 'name')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Contact $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'getContactById'; data = $result }
}

function Invoke-GetContactByName {
  param($Params)
  $name = Get-Param $Params 'contactName'
  if (-not $name) { throw 'Contact Name is required' }
  Write-XYProgress 0.4 "Searching contacts for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "tenancy/contacts/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No contacts found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'Contact Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Title', (Get-SafeProperty $found[0] 'title')), @('Email', (Get-SafeProperty $found[0] 'email')), @('Phone', (Get-SafeProperty $found[0] 'phone'))); caption = "Contact $(Get-SafeProperty $found[0] 'name')" } }
    return @{ tool = 'getContactByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Title', 'Email', 'Group')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'title'), (Get-SafeProperty $item 'email'), (Get-SafeNestedProperty $item 'group' 'name')) }
  Write-XY @{ table = @{ title = "Contacts matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) contact(s) found" } }
  return @{ tool = 'getContactByName'; count = $found.Count; data = $found }
}

function Invoke-GetContactByDescription {
  param($Params)
  $description = Get-Param $Params 'contactDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching contacts by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'tenancy/contacts/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No contacts found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Title', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'title'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Contacts matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) contact(s) found" } }
  return @{ tool = 'getContactByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateContact {
  param($Params, $JobInput)
  $name = Get-InputValue $Params $JobInput 'newContactName'
  if (-not $name) { throw 'Contact Name is required' }
  Write-XYProgress 0.4 "Creating contact $name..."
  $body = @{ name = $name }
  $title = Get-Param $Params 'newContactTitle'; if ($title) { $body.title = $title }
  $phone = Get-Param $Params 'newContactPhone'; if ($phone) { $body.phone = $phone }
  $email = Get-Param $Params 'newContactEmail'; if ($email) { $body.email = $email }
  $groupInput = Get-Param $Params 'newContactGroup'
  if ($groupInput) { $body.group = Resolve-NBContactGroup -Value $groupInput }
  $desc = Get-Param $Params 'newContactDescription'; if ($desc) { $body.description = $desc }
  $result = Invoke-NetBoxAPI -Endpoint 'tenancy/contacts/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Contact Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Email', (Get-SafeProperty $result 'email'))); caption = "Successfully created contact $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'createContact'; data = $result }
}

function Invoke-DeleteContact {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteContactId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching contact $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "tenancy/contacts/$id/")
  if (-not $existing) { throw "Contact not found with ID: $id." }
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting contact $label..."
  Invoke-NetBoxAPI -Endpoint "tenancy/contacts/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Contact Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted contact $label" } }
  return @{ tool = 'deleteContact'; deleted = $true; data = $existing }
}
#endregion

#region Contact Role Tools
function Invoke-ListContactRoles {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching contact roles...'
  $endpoint = 'tenancy/contact-roles/'
  $name = Get-Param $Params 'contactRoleNameFilter'
  if ($name) { $endpoint += "?name=$([uri]::EscapeDataString($name))" }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Slug', 'Description')
  $rows = @(); foreach ($item in $results) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = 'Contact Roles'; header = $headers; rows = $rows; caption = "$resultCount contact role(s) found" } }
  Export-ListData -Title 'NetBox Contact Roles' -Headers $headers -Rows $rows -Caption "$resultCount contact role(s) found" -BaseName 'netbox_contact_roles' -Cwd $Cwd
  return @{ tool = 'listContactRoles'; count = $resultCount; data = $results }
}

function Invoke-GetContactRoleById {
  param($Params)
  $id = Get-Param $Params 'contactRoleId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching contact role $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "tenancy/contact-roles/$id/")
  Write-XY @{ table = @{ title = 'Contact Role Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Contact Role $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'getContactRoleById'; data = $result }
}

function Invoke-GetContactRoleByName {
  param($Params)
  $name = Get-Param $Params 'contactRoleName'
  if (-not $name) { throw 'Role Name is required' }
  Write-XYProgress 0.4 "Searching contact roles for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "tenancy/contact-roles/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No contact roles found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'Contact Role Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Slug', (Get-SafeProperty $found[0] 'slug'))); caption = "Contact Role $(Get-SafeProperty $found[0] 'name')" } }
    return @{ tool = 'getContactRoleByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Slug', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Contact Roles matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) contact role(s) found" } }
  return @{ tool = 'getContactRoleByName'; count = $found.Count; data = $found }
}

function Invoke-GetContactRoleByDescription {
  param($Params)
  $description = Get-Param $Params 'contactRoleDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching contact roles by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'tenancy/contact-roles/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No contact roles found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Contact Roles matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) contact role(s) found" } }
  return @{ tool = 'getContactRoleByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateContactRole {
  param($Params, $JobInput)
  $name = Get-InputValue $Params $JobInput 'newContactRoleName'
  if (-not $name) { throw 'Role Name is required' }
  Write-XYProgress 0.4 "Creating contact role $name..."
  $slug = Get-Param $Params 'newContactRoleSlug'
  if (-not $slug) { $slug = ($name -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body = @{ name = $name; slug = $slug }
  $desc = Get-Param $Params 'newContactRoleDescription'; if ($desc) { $body.description = $desc }
  $result = Invoke-NetBoxAPI -Endpoint 'tenancy/contact-roles/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Contact Role Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug'))); caption = "Successfully created contact role $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'createContactRole'; data = $result }
}

function Invoke-DeleteContactRole {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteContactRoleId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching contact role $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "tenancy/contact-roles/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting contact role $label..."
  Invoke-NetBoxAPI -Endpoint "tenancy/contact-roles/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Contact Role Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted contact role $label" } }
  return @{ tool = 'deleteContactRole'; deleted = $true; data = $existing }
}
#endregion

#region Contact Group Tools
function Invoke-ListContactGroups {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching contact groups...'
  $endpoint = 'tenancy/contact-groups/'
  $name = Get-Param $Params 'contactGroupNameFilter'
  if ($name) { $endpoint += "?name=$([uri]::EscapeDataString($name))" }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Slug', 'Parent', 'Description')
  $rows = @(); foreach ($item in $results) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeNestedProperty $item 'parent' 'name'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = 'Contact Groups'; header = $headers; rows = $rows; caption = "$resultCount contact group(s) found" } }
  Export-ListData -Title 'NetBox Contact Groups' -Headers $headers -Rows $rows -Caption "$resultCount contact group(s) found" -BaseName 'netbox_contact_groups' -Cwd $Cwd
  return @{ tool = 'listContactGroups'; count = $resultCount; data = $results }
}

function Invoke-GetContactGroupById {
  param($Params)
  $id = Get-Param $Params 'contactGroupId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching contact group $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "tenancy/contact-groups/$id/")
  Write-XY @{ table = @{ title = 'Contact Group Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Parent', (Get-SafeNestedProperty $result 'parent' 'name')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Contact Group $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'getContactGroupById'; data = $result }
}

function Invoke-GetContactGroupByName {
  param($Params)
  $name = Get-Param $Params 'contactGroupName'
  if (-not $name) { throw 'Group Name is required' }
  Write-XYProgress 0.4 "Searching contact groups for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "tenancy/contact-groups/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No contact groups found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'Contact Group Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Slug', (Get-SafeProperty $found[0] 'slug')), @('Parent', (Get-SafeNestedProperty $found[0] 'parent' 'name'))); caption = "Contact Group $(Get-SafeProperty $found[0] 'name')" } }
    return @{ tool = 'getContactGroupByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Slug', 'Parent')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeNestedProperty $item 'parent' 'name')) }
  Write-XY @{ table = @{ title = "Contact Groups matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) contact group(s) found" } }
  return @{ tool = 'getContactGroupByName'; count = $found.Count; data = $found }
}

function Invoke-GetContactGroupByDescription {
  param($Params)
  $description = Get-Param $Params 'contactGroupDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching contact groups by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'tenancy/contact-groups/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No contact groups found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Contact Groups matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) contact group(s) found" } }
  return @{ tool = 'getContactGroupByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateContactGroup {
  param($Params, $JobInput)
  $name = Get-InputValue $Params $JobInput 'newContactGroupName'
  if (-not $name) { throw 'Group Name is required' }
  Write-XYProgress 0.4 "Creating contact group $name..."
  $slug = Get-Param $Params 'newContactGroupSlug'
  if (-not $slug) { $slug = ($name -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body = @{ name = $name; slug = $slug }
  $parentInput = Get-Param $Params 'newContactGroupParent'
  if ($parentInput) { $body.parent = Resolve-NBContactGroup -Value $parentInput }
  $desc = Get-Param $Params 'newContactGroupDescription'; if ($desc) { $body.description = $desc }
  $result = Invoke-NetBoxAPI -Endpoint 'tenancy/contact-groups/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Contact Group Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug'))); caption = "Successfully created contact group $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'createContactGroup'; data = $result }
}

function Invoke-DeleteContactGroup {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteContactGroupId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching contact group $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "tenancy/contact-groups/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting contact group $label..."
  Invoke-NetBoxAPI -Endpoint "tenancy/contact-groups/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Contact Group Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted contact group $label" } }
  return @{ tool = 'deleteContactGroup'; deleted = $true; data = $existing }
}
#endregion

#region Contact Assignment Tools
function Invoke-ListContactAssignments {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching contact assignments...'
  $queryParts = @()
  $contact = Get-Param $Params 'assignmentContactFilter'
  $contentType = Get-Param $Params 'assignmentContentTypeFilter'
  if ($contact) {
    if ($contact -match '^\d+$') { $queryParts += "contact_id=$contact" }
    else { $queryParts += "contact=$([uri]::EscapeDataString($contact))" }
  }
  if ($contentType -and $contentType -ne 'all') { $queryParts += "content_type=$([uri]::EscapeDataString($contentType))" }
  $endpoint = 'tenancy/contact-assignments/'
  if ($queryParts.Count -gt 0) { $endpoint += '?' + ($queryParts -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Contact', 'Role', 'Content Type', 'Object', 'Priority')
  $rows = @()
  foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeNestedProperty $item 'contact' 'name'), (Get-SafeNestedProperty $item 'role' 'name'), (Get-SafeProperty $item 'content_type'), (Get-SafeNestedProperty $item 'object' 'display'), (Get-SafeNestedProperty $item 'priority' 'label'))
  }
  Write-XY @{ table = @{ title = 'Contact Assignments'; header = $headers; rows = $rows; caption = "$resultCount assignment(s) found" } }
  Export-ListData -Title 'NetBox Contact Assignments' -Headers $headers -Rows $rows -Caption "$resultCount assignment(s) found" -BaseName 'netbox_contact_assignments' -Cwd $Cwd
  return @{ tool = 'listContactAssignments'; count = $resultCount; data = $results }
}

function Invoke-GetContactAssignmentById {
  param($Params)
  $id = Get-Param $Params 'contactAssignmentId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching contact assignment $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "tenancy/contact-assignments/$id/")
  Write-XY @{ table = @{ title = 'Contact Assignment Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Contact', (Get-SafeNestedProperty $result 'contact' 'name')), @('Role', (Get-SafeNestedProperty $result 'role' 'name')), @('Content Type', (Get-SafeProperty $result 'content_type')), @('Object', (Get-SafeNestedProperty $result 'object' 'display')), @('Priority', (Get-SafeNestedProperty $result 'priority' 'label'))); caption = "Contact Assignment $id" } }
  return @{ tool = 'getContactAssignmentById'; data = $result }
}

function Invoke-CreateContactAssignment {
  param($Params, $JobInput)
  $contentType = Get-Param $Params 'newAssignmentContentType'
  $objectId = Get-Param $Params 'newAssignmentObjectId'
  $contactInput = Get-InputValue $Params $JobInput 'newAssignmentContact'
  $roleInput = Get-Param $Params 'newAssignmentRole'
  if (-not $contentType) { throw 'Content Type is required' }
  if (-not $objectId) { throw 'Object ID is required' }
  if (-not $contactInput) { throw 'Contact is required' }
  if (-not $roleInput) { throw 'Role is required' }
  Write-XYProgress 0.4 "Creating contact assignment..."
  $contactId = Resolve-NBContact -Value $contactInput
  $roleId = Resolve-NBContactRole -Value $roleInput
  $body = @{ content_type = $contentType; object_id = [int]$objectId; contact = $contactId; role = $roleId }
  $priority = Get-Param $Params 'newAssignmentPriority'
  if ($priority) { $body.priority = $priority }
  $result = Invoke-NetBoxAPI -Endpoint 'tenancy/contact-assignments/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Contact Assignment Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Contact', (Get-SafeNestedProperty $result 'contact' 'name')), @('Role', (Get-SafeNestedProperty $result 'role' 'name')), @('Object', (Get-SafeNestedProperty $result 'object' 'display'))); caption = "Successfully created contact assignment" } }
  return @{ tool = 'createContactAssignment'; data = $result }
}

function Invoke-DeleteContactAssignment {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteContactAssignmentId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching contact assignment $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "tenancy/contact-assignments/$id/")
  Write-XYProgress 0.6 "Deleting contact assignment $id..."
  Invoke-NetBoxAPI -Endpoint "tenancy/contact-assignments/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Contact Assignment Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Contact', (Get-SafeNestedProperty $existing 'contact' 'name')), @('Role', (Get-SafeNestedProperty $existing 'role' 'name'))); caption = "Successfully deleted contact assignment $id" } }
  return @{ tool = 'deleteContactAssignment'; deleted = $true; data = $existing }
}
#endregion

#region Tag Tools
function Invoke-ListTags {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching tags...'
  $endpoint = 'extras/tags/'
  $name = Get-Param $Params 'tagNameFilter'
  if ($name) { $endpoint += "?name=$([uri]::EscapeDataString($name))" }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  # Build HTML table with clickable color links
  $htmlRows = ''
  $exportRows = @()
  foreach ($item in $results) {
    $c = Get-SafeProperty $item 'color'
    $colorLink = Format-TagColorLink $c
    $colorText = Format-TagColorDisplay $c
    $safeName = ConvertTo-HtmlSafe (Get-SafeProperty $item 'name')
    $safeSlug = ConvertTo-HtmlSafe (Get-SafeProperty $item 'slug')
    $safeDesc = ConvertTo-HtmlSafe (Get-SafeProperty $item 'description')
    $htmlRows += "<tr><td style=`"padding:8px 12px;`">$($item.id)</td><td style=`"padding:8px 12px;`">$safeName</td><td style=`"padding:8px 12px;`">$safeSlug</td><td style=`"padding:8px 12px;`">$colorLink</td><td style=`"padding:8px 12px;`">$safeDesc</td></tr>"
    $exportRows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), $colorText, (Get-SafeProperty $item 'description'))
  }
  $htmlContent = "<div class=`"markdown-body`"><table style=`"width:100%;border-collapse:collapse;`"><tr><th style=`"padding:8px 12px;`">ID</th><th style=`"padding:8px 12px;`">Name</th><th style=`"padding:8px 12px;`">Slug</th><th style=`"padding:8px 12px;`">Color</th><th style=`"padding:8px 12px;`">Description</th></tr>$htmlRows</table></div>"
  Write-XY @{ html = @{ title = 'Tags'; content = $htmlContent; caption = "$resultCount tag(s) found" } }
  $headers = @('ID', 'Name', 'Slug', 'Color', 'Description')
  Export-ListData -Title 'NetBox Tags' -Headers $headers -Rows $exportRows -Caption "$resultCount tag(s) found" -BaseName 'netbox_tags' -Cwd $Cwd
  return @{ tool = 'listTags'; count = $resultCount; data = $results }
}

function Invoke-GetTagById {
  param($Params)
  $id = Get-Param $Params 'tagId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching tag $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "extras/tags/$id/")
  $colorLink = Format-TagColorLink (Get-SafeProperty $result 'color')
  $html = "<div class=`"markdown-body`"><table style=`"width:100%;border-collapse:collapse;`"><tr><th style=`"padding:8px 12px;`">Property</th><th style=`"padding:8px 12px;`">Value</th></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">ID</td><td style=`"padding:8px 12px;`">$($result.id)</td></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">Name</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $result 'name'))</td></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">Slug</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $result 'slug'))</td></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">Color</td><td style=`"padding:8px 12px;`">$colorLink</td></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">Description</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $result 'description'))</td></tr>"
  $html += "</table></div>"
  Write-XY @{ html = @{ title = 'Tag Details'; content = $html; caption = "Tag $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'getTagById'; data = $result }
}

function Invoke-GetTagByName {
  param($Params)
  $name = Get-Param $Params 'tagName'
  if (-not $name) { throw 'Tag Name is required' }
  Write-XYProgress 0.4 "Searching tags for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "extras/tags/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No tags found matching '$name'." }
  if ($found.Count -eq 1) {
    $colorLink = Format-TagColorLink (Get-SafeProperty $found[0] 'color')
    $html = "<div class=`"markdown-body`"><table style=`"width:100%;border-collapse:collapse;`"><tr><th style=`"padding:8px 12px;`">Property</th><th style=`"padding:8px 12px;`">Value</th></tr>"
    $html += "<tr><td style=`"padding:8px 12px;`">ID</td><td style=`"padding:8px 12px;`">$($found[0].id)</td></tr>"
    $html += "<tr><td style=`"padding:8px 12px;`">Name</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $found[0] 'name'))</td></tr>"
    $html += "<tr><td style=`"padding:8px 12px;`">Slug</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $found[0] 'slug'))</td></tr>"
    $html += "<tr><td style=`"padding:8px 12px;`">Color</td><td style=`"padding:8px 12px;`">$colorLink</td></tr>"
    $html += "</table></div>"
    Write-XY @{ html = @{ title = 'Tag Details'; content = $html; caption = "Tag $(Get-SafeProperty $found[0] 'name')" } }
    return @{ tool = 'getTagByName'; data = $found[0] }
  }
  $htmlRows = ''
  foreach ($item in $found) {
    $colorLink = Format-TagColorLink (Get-SafeProperty $item 'color')
    $htmlRows += "<tr><td style=`"padding:8px 12px;`">$($item.id)</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $item 'name'))</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $item 'slug'))</td><td style=`"padding:8px 12px;`">$colorLink</td></tr>"
  }
  $htmlContent = "<div class=`"markdown-body`"><table style=`"width:100%;border-collapse:collapse;`"><tr><th style=`"padding:8px 12px;`">ID</th><th style=`"padding:8px 12px;`">Name</th><th style=`"padding:8px 12px;`">Slug</th><th style=`"padding:8px 12px;`">Color</th></tr>$htmlRows</table></div>"
  Write-XY @{ html = @{ title = "Tags matching '$name'"; content = $htmlContent; caption = "$($found.Count) tag(s) found" } }
  return @{ tool = 'getTagByName'; count = $found.Count; data = $found }
}

function Invoke-GetTagByDescription {
  param($Params)
  $description = Get-Param $Params 'tagDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching tags by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'extras/tags/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No tags found with description matching '$description'." }
  $htmlRows = ''
  foreach ($item in $found) {
    $colorLink = Format-TagColorLink (Get-SafeProperty $item 'color')
    $htmlRows += "<tr><td style=`"padding:8px 12px;`">$($item.id)</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $item 'name'))</td><td style=`"padding:8px 12px;`">$colorLink</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $item 'description'))</td></tr>"
  }
  $htmlContent = "<div class=`"markdown-body`"><table style=`"width:100%;border-collapse:collapse;`"><tr><th style=`"padding:8px 12px;`">ID</th><th style=`"padding:8px 12px;`">Name</th><th style=`"padding:8px 12px;`">Color</th><th style=`"padding:8px 12px;`">Description</th></tr>$htmlRows</table></div>"
  Write-XY @{ html = @{ title = "Tags matching description '$(ConvertTo-HtmlSafe $description)'"; content = $htmlContent; caption = "$($found.Count) tag(s) found" } }
  return @{ tool = 'getTagByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateTag {
  param($Params, $JobInput)
  $name = Get-InputValue $Params $JobInput 'newTagName'
  if (-not $name) { throw 'Tag Name is required' }
  Write-XYProgress 0.4 "Creating tag $name..."
  $slug = Get-Param $Params 'newTagSlug'
  if (-not $slug) { $slug = ($name -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body = @{ name = $name; slug = $slug }
  $color = Get-Param $Params 'newTagColor'
  if ($color) { $body.color = ($color -replace '^#', '').ToLower() } else { $body.color = '9e9e9e' }
  $desc = Get-Param $Params 'newTagDescription'; if ($desc) { $body.description = $desc }
  $result = Invoke-NetBoxAPI -Endpoint 'extras/tags/' -Method 'POST' -Body $body
  $colorLink = Format-TagColorLink (Get-SafeProperty $result 'color')
  $html = "<div class=`"markdown-body`"><table style=`"width:100%;border-collapse:collapse;`"><tr><th style=`"padding:8px 12px;`">Property</th><th style=`"padding:8px 12px;`">Value</th></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">ID</td><td style=`"padding:8px 12px;`">$($result.id)</td></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">Name</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $result 'name'))</td></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">Slug</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe (Get-SafeProperty $result 'slug'))</td></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">Color</td><td style=`"padding:8px 12px;`">$colorLink</td></tr>"
  $html += "</table></div>"
  Write-XY @{ html = @{ title = 'Tag Created'; content = $html; caption = "Successfully created tag $(Get-SafeProperty $result 'name')" } }
  return @{ tool = 'createTag'; data = $result }
}

function Invoke-DeleteTag {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteTagId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching tag $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "extras/tags/$id/")
  if (-not $existing) { throw "Tag not found with ID: $id." }
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting tag $label..."
  Invoke-NetBoxAPI -Endpoint "extras/tags/$id/" -Method 'DELETE'
  $colorLink = Format-TagColorLink (Get-SafeProperty $existing 'color')
  $html = "<div class=`"markdown-body`"><table style=`"width:100%;border-collapse:collapse;`"><tr><th style=`"padding:8px 12px;`">Property</th><th style=`"padding:8px 12px;`">Value</th></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">ID</td><td style=`"padding:8px 12px;`">$($existing.id)</td></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">Name</td><td style=`"padding:8px 12px;`">$(ConvertTo-HtmlSafe $label)</td></tr>"
  $html += "<tr><td style=`"padding:8px 12px;`">Color</td><td style=`"padding:8px 12px;`">$colorLink</td></tr>"
  $html += "</table></div>"
  Write-XY @{ html = @{ title = 'Tag Deleted'; content = $html; caption = "Successfully deleted tag $label" } }
  return @{ tool = 'deleteTag'; deleted = $true; data = $existing }
}
#endregion


#region Regions Tools
function Invoke-ListRegions {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching regions...'
  $endpoint = 'dcim/regions/'
  $name = Get-Param $Params 'regionNameFilter'
  $qs = @()
  if ($name) { $qs += "name=$([uri]::EscapeDataString($name))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Slug', 'Parent', 'Site Count', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeNestedProperty $item 'parent' 'name'), (Get-SafeProperty $item 'site_count'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Regions'; header = $headers; rows = $rows; caption = "$resultCount regions found" } }
  Export-ListData -Title 'NetBox Regions' -Headers $headers -Rows $rows -Caption "$resultCount regions found" -BaseName 'netbox_regions' -Cwd $Cwd
  return @{ tool = 'listRegions'; count = $resultCount; data = $results }
}

function Invoke-GetRegionById {
  param($Params)
  $id = Get-Param $Params 'regionId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching region $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/regions/$id/")
  Write-XY @{ table = @{ title = 'Region Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Parent', (Get-SafeNestedProperty $result 'parent' 'name')), @('Site Count', (Get-SafeProperty $result 'site_count')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Region $id" } }
  return @{ tool = 'getRegionById'; data = $result }
}

function Invoke-GetRegionByName {
  param($Params)
  $name = Get-Param $Params 'regionName'
  if (-not $name) { throw 'Region Name is required' }
  Write-XYProgress 0.4 "Searching regions for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/regions/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No regions found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'Region Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Slug', (Get-SafeProperty $found[0] 'slug')), @('Parent', (Get-SafeNestedProperty $found[0] 'parent' 'name')), @('Site Count', (Get-SafeProperty $found[0] 'site_count')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "Region found" } }
    return @{ tool = 'getRegionByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Slug', 'Parent', 'Site Count')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeNestedProperty $item 'parent' 'name'), (Get-SafeProperty $item 'site_count')) }
  Write-XY @{ table = @{ title = "Regions matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) regions found" } }
  return @{ tool = 'getRegionByName'; count = $found.Count; data = $found }
}

function Invoke-GetRegionByDescription {
  param($Params)
  $description = Get-Param $Params 'regionDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching regions by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'dcim/regions/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No regions found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Regions matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) regions found" } }
  return @{ tool = 'getRegionByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateRegion {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newRegionName'
  if (-not $nameVal) { throw 'Name is required' }
  Write-XYProgress 0.4 "Creating region $nameVal..."
  $body = @{ name = $nameVal }
  $slug = Get-Param $Params 'newRegionSlug'
  if (-not $slug) { $slug = ($nameVal -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body.slug = $slug
  $val = Get-Param $Params 'newRegionParent'
  if ($val) { $body.parent = Resolve-NBGeneric -Value $val -Endpoint 'dcim/regions/' -Label 'Parent' }
  $val = Get-Param $Params 'newRegionDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/regions/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Region Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Parent', (Get-SafeNestedProperty $result 'parent' 'name')), @('Site Count', (Get-SafeProperty $result 'site_count'))); caption = "Successfully created region" } }
  return @{ tool = 'createRegion'; data = $result }
}

function Invoke-DeleteRegion {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteRegionId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching region $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/regions/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting region $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/regions/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Region Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted region $label" } }
  return @{ tool = 'deleteRegion'; deleted = $true; data = $existing }
}
#endregion

#region Site Groups Tools
function Invoke-ListSiteGroups {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching site groups...'
  $endpoint = 'dcim/site-groups/'
  $name = Get-Param $Params 'siteGroupNameFilter'
  $qs = @()
  if ($name) { $qs += "name=$([uri]::EscapeDataString($name))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Slug', 'Parent', 'Site Count', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeNestedProperty $item 'parent' 'name'), (Get-SafeProperty $item 'site_count'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Site Groups'; header = $headers; rows = $rows; caption = "$resultCount site groups found" } }
  Export-ListData -Title 'NetBox Site Groups' -Headers $headers -Rows $rows -Caption "$resultCount site groups found" -BaseName 'netbox_sitegroups' -Cwd $Cwd
  return @{ tool = 'listSiteGroups'; count = $resultCount; data = $results }
}

function Invoke-GetSiteGroupById {
  param($Params)
  $id = Get-Param $Params 'siteGroupId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching sitegroup $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/site-groups/$id/")
  Write-XY @{ table = @{ title = 'SiteGroup Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Parent', (Get-SafeNestedProperty $result 'parent' 'name')), @('Site Count', (Get-SafeProperty $result 'site_count')), @('Description', (Get-SafeProperty $result 'description'))); caption = "SiteGroup $id" } }
  return @{ tool = 'getSiteGroupById'; data = $result }
}

function Invoke-GetSiteGroupByName {
  param($Params)
  $name = Get-Param $Params 'siteGroupName'
  if (-not $name) { throw 'Site Group Name is required' }
  Write-XYProgress 0.4 "Searching site groups for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/site-groups/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No site groups found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'SiteGroup Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Slug', (Get-SafeProperty $found[0] 'slug')), @('Parent', (Get-SafeNestedProperty $found[0] 'parent' 'name')), @('Site Count', (Get-SafeProperty $found[0] 'site_count')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "SiteGroup found" } }
    return @{ tool = 'getSiteGroupByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Slug', 'Parent', 'Site Count')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeNestedProperty $item 'parent' 'name'), (Get-SafeProperty $item 'site_count')) }
  Write-XY @{ table = @{ title = "Site Groups matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) site groups found" } }
  return @{ tool = 'getSiteGroupByName'; count = $found.Count; data = $found }
}

function Invoke-GetSiteGroupByDescription {
  param($Params)
  $description = Get-Param $Params 'siteGroupDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching site groups by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'dcim/site-groups/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No site groups found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Site Groups matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) site groups found" } }
  return @{ tool = 'getSiteGroupByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateSiteGroup {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newSiteGroupName'
  if (-not $nameVal) { throw 'Name is required' }
  Write-XYProgress 0.4 "Creating sitegroup $nameVal..."
  $body = @{ name = $nameVal }
  $slug = Get-Param $Params 'newSiteGroupSlug'
  if (-not $slug) { $slug = ($nameVal -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body.slug = $slug
  $val = Get-Param $Params 'newSiteGroupParent'
  if ($val) { $body.parent = Resolve-NBGeneric -Value $val -Endpoint 'dcim/site-groups/' -Label 'Parent' }
  $val = Get-Param $Params 'newSiteGroupDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/site-groups/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'SiteGroup Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Parent', (Get-SafeNestedProperty $result 'parent' 'name')), @('Site Count', (Get-SafeProperty $result 'site_count'))); caption = "Successfully created sitegroup" } }
  return @{ tool = 'createSiteGroup'; data = $result }
}

function Invoke-DeleteSiteGroup {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteSiteGroupId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching sitegroup $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/site-groups/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting sitegroup $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/site-groups/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'SiteGroup Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted sitegroup $label" } }
  return @{ tool = 'deleteSiteGroup'; deleted = $true; data = $existing }
}
#endregion

#region Locations Tools
function Invoke-ListLocations {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching locations...'
  $endpoint = 'dcim/locations/'
  $name = Get-Param $Params 'locationNameFilter'
  $site = Get-Param $Params 'locationSiteFilter'
  $qs = @()
  if ($name) { $qs += "name=$([uri]::EscapeDataString($name))" }
  if ($site) { $qs += "site=$([uri]::EscapeDataString($site))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Slug', 'Site', 'Parent', 'Status', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeNestedProperty $item 'site' 'name'), (Get-SafeNestedProperty $item 'parent' 'name'), (Get-SafeNestedProperty $item 'status' 'label'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Locations'; header = $headers; rows = $rows; caption = "$resultCount locations found" } }
  Export-ListData -Title 'NetBox Locations' -Headers $headers -Rows $rows -Caption "$resultCount locations found" -BaseName 'netbox_locations' -Cwd $Cwd
  return @{ tool = 'listLocations'; count = $resultCount; data = $results }
}

function Invoke-GetLocationById {
  param($Params)
  $id = Get-Param $Params 'locationId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching location $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/locations/$id/")
  Write-XY @{ table = @{ title = 'Location Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Site', (Get-SafeNestedProperty $result 'site' 'name')), @('Parent', (Get-SafeNestedProperty $result 'parent' 'name')), @('Status', (Get-SafeNestedProperty $result 'status' 'label')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Location $id" } }
  return @{ tool = 'getLocationById'; data = $result }
}

function Invoke-GetLocationByName {
  param($Params)
  $name = Get-Param $Params 'locationName'
  if (-not $name) { throw 'Location Name is required' }
  Write-XYProgress 0.4 "Searching locations for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/locations/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No locations found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'Location Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Slug', (Get-SafeProperty $found[0] 'slug')), @('Site', (Get-SafeNestedProperty $found[0] 'site' 'name')), @('Parent', (Get-SafeNestedProperty $found[0] 'parent' 'name')), @('Status', (Get-SafeNestedProperty $found[0] 'status' 'label')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "Location found" } }
    return @{ tool = 'getLocationByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Slug', 'Site', 'Parent', 'Status')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Get-SafeNestedProperty $item 'site' 'name'), (Get-SafeNestedProperty $item 'parent' 'name'), (Get-SafeNestedProperty $item 'status' 'label')) }
  Write-XY @{ table = @{ title = "Locations matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) locations found" } }
  return @{ tool = 'getLocationByName'; count = $found.Count; data = $found }
}

function Invoke-GetLocationByDescription {
  param($Params)
  $description = Get-Param $Params 'locationDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching locations by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'dcim/locations/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No locations found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Locations matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) locations found" } }
  return @{ tool = 'getLocationByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateLocation {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newLocationName'
  if (-not $nameVal) { throw 'Name is required' }
  Write-XYProgress 0.4 "Creating location $nameVal..."
  $body = @{ name = $nameVal }
  $slug = Get-Param $Params 'newLocationSlug'
  if (-not $slug) { $slug = ($nameVal -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body.slug = $slug
  $val = Get-Param $Params 'newLocationSite'
  if (-not $val) { throw 'Site is required' }
  if ($val) { $body.site = Resolve-NBSite -Value $val }
  $val = Get-Param $Params 'newLocationParent'
  if ($val) { $body.parent = Resolve-NBGeneric -Value $val -Endpoint 'dcim/locations/' -Label 'Parent' }
  $val = Get-Param $Params 'newLocationStatus'
  if ($val) { $body.status = $val }
  $val = Get-Param $Params 'newLocationDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/locations/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Location Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Site', (Get-SafeNestedProperty $result 'site' 'name')), @('Parent', (Get-SafeNestedProperty $result 'parent' 'name'))); caption = "Successfully created location" } }
  return @{ tool = 'createLocation'; data = $result }
}

function Invoke-DeleteLocation {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteLocationId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching location $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/locations/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting location $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/locations/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Location Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted location $label" } }
  return @{ tool = 'deleteLocation'; deleted = $true; data = $existing }
}
#endregion

#region Device Roles Tools
function Invoke-ListDeviceRoles {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching device roles...'
  $endpoint = 'dcim/device-roles/'
  $name = Get-Param $Params 'deviceRoleNameFilter'
  $qs = @()
  if ($name) { $qs += "name=$([uri]::EscapeDataString($name))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Slug', 'Color', 'VM Role', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Format-TagColorDisplay (Get-SafeProperty $item 'color')), (Get-SafeProperty $item 'vm_role'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Device Roles'; header = $headers; rows = $rows; caption = "$resultCount device roles found" } }
  Export-ListData -Title 'NetBox Device Roles' -Headers $headers -Rows $rows -Caption "$resultCount device roles found" -BaseName 'netbox_deviceroles' -Cwd $Cwd
  return @{ tool = 'listDeviceRoles'; count = $resultCount; data = $results }
}

function Invoke-GetDeviceRoleById {
  param($Params)
  $id = Get-Param $Params 'deviceRoleId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching devicerole $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/device-roles/$id/")
  Write-XY @{ table = @{ title = 'DeviceRole Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Color', (Format-TagColorDisplay (Get-SafeProperty $result 'color'))), @('VM Role', (Get-SafeProperty $result 'vm_role')), @('Description', (Get-SafeProperty $result 'description'))); caption = "DeviceRole $id" } }
  return @{ tool = 'getDeviceRoleById'; data = $result }
}

function Invoke-GetDeviceRoleByName {
  param($Params)
  $name = Get-Param $Params 'deviceRoleName'
  if (-not $name) { throw 'Device Role Name is required' }
  Write-XYProgress 0.4 "Searching device roles for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/device-roles/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No device roles found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'DeviceRole Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Slug', (Get-SafeProperty $found[0] 'slug')), @('Color', (Format-TagColorDisplay (Get-SafeProperty $found[0] 'color'))), @('VM Role', (Get-SafeProperty $found[0] 'vm_role')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "DeviceRole found" } }
    return @{ tool = 'getDeviceRoleByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Slug', 'Color', 'VM Role')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Format-TagColorDisplay (Get-SafeProperty $item 'color')), (Get-SafeProperty $item 'vm_role')) }
  Write-XY @{ table = @{ title = "Device Roles matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) device roles found" } }
  return @{ tool = 'getDeviceRoleByName'; count = $found.Count; data = $found }
}

function Invoke-GetDeviceRoleByDescription {
  param($Params)
  $description = Get-Param $Params 'deviceRoleDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching device roles by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'dcim/device-roles/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No device roles found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Color', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Format-TagColorDisplay (Get-SafeProperty $item 'color')), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Device Roles matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) device roles found" } }
  return @{ tool = 'getDeviceRoleByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateDeviceRole {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newDeviceRoleName'
  if (-not $nameVal) { throw 'Name is required' }
  Write-XYProgress 0.4 "Creating devicerole $nameVal..."
  $body = @{ name = $nameVal }
  $slug = Get-Param $Params 'newDeviceRoleSlug'
  if (-not $slug) { $slug = ($nameVal -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body.slug = $slug
  $color = Get-Param $Params 'newDeviceRoleColor'
  if ($color) { $body.color = ($color -replace '^#', '').ToLower() } else { $body.color = '9e9e9e' }
  $val = Get-Param $Params 'newDeviceRoleVmRole'
  if ($val -eq '1' -or $val -eq 'true') { $body.vmrole = $true }
  $val = Get-Param $Params 'newDeviceRoleDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/device-roles/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'DeviceRole Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Color', (Format-TagColorDisplay (Get-SafeProperty $result 'color'))), @('VM Role', (Get-SafeProperty $result 'vm_role'))); caption = "Successfully created devicerole" } }
  return @{ tool = 'createDeviceRole'; data = $result }
}

function Invoke-DeleteDeviceRole {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteDeviceRoleId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching devicerole $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/device-roles/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting devicerole $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/device-roles/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'DeviceRole Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted devicerole $label" } }
  return @{ tool = 'deleteDeviceRole'; deleted = $true; data = $existing }
}
#endregion

#region Rack Roles Tools
function Invoke-ListRackRoles {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching rack roles...'
  $endpoint = 'dcim/rack-roles/'
  $name = Get-Param $Params 'rackRoleNameFilter'
  $qs = @()
  if ($name) { $qs += "name=$([uri]::EscapeDataString($name))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Slug', 'Color', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Format-TagColorDisplay (Get-SafeProperty $item 'color')), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Rack Roles'; header = $headers; rows = $rows; caption = "$resultCount rack roles found" } }
  Export-ListData -Title 'NetBox Rack Roles' -Headers $headers -Rows $rows -Caption "$resultCount rack roles found" -BaseName 'netbox_rackroles' -Cwd $Cwd
  return @{ tool = 'listRackRoles'; count = $resultCount; data = $results }
}

function Invoke-GetRackRoleById {
  param($Params)
  $id = Get-Param $Params 'rackRoleId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching rackrole $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/rack-roles/$id/")
  Write-XY @{ table = @{ title = 'RackRole Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Color', (Format-TagColorDisplay (Get-SafeProperty $result 'color'))), @('Description', (Get-SafeProperty $result 'description'))); caption = "RackRole $id" } }
  return @{ tool = 'getRackRoleById'; data = $result }
}

function Invoke-GetRackRoleByName {
  param($Params)
  $name = Get-Param $Params 'rackRoleName'
  if (-not $name) { throw 'Rack Role Name is required' }
  Write-XYProgress 0.4 "Searching rack roles for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/rack-roles/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No rack roles found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'RackRole Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Slug', (Get-SafeProperty $found[0] 'slug')), @('Color', (Format-TagColorDisplay (Get-SafeProperty $found[0] 'color'))), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "RackRole found" } }
    return @{ tool = 'getRackRoleByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Slug', 'Color')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'slug'), (Format-TagColorDisplay (Get-SafeProperty $item 'color'))) }
  Write-XY @{ table = @{ title = "Rack Roles matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) rack roles found" } }
  return @{ tool = 'getRackRoleByName'; count = $found.Count; data = $found }
}

function Invoke-GetRackRoleByDescription {
  param($Params)
  $description = Get-Param $Params 'rackRoleDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching rack roles by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'dcim/rack-roles/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No rack roles found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Color', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Format-TagColorDisplay (Get-SafeProperty $item 'color')), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Rack Roles matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) rack roles found" } }
  return @{ tool = 'getRackRoleByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateRackRole {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newRackRoleName'
  if (-not $nameVal) { throw 'Name is required' }
  Write-XYProgress 0.4 "Creating rackrole $nameVal..."
  $body = @{ name = $nameVal }
  $slug = Get-Param $Params 'newRackRoleSlug'
  if (-not $slug) { $slug = ($nameVal -replace '[^a-zA-Z0-9]', '-').ToLower().Trim('-') -replace '-+', '-' }
  $body.slug = $slug
  $color = Get-Param $Params 'newRackRoleColor'
  if ($color) { $body.color = ($color -replace '^#', '').ToLower() } else { $body.color = '9e9e9e' }
  $val = Get-Param $Params 'newRackRoleDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/rack-roles/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'RackRole Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Slug', (Get-SafeProperty $result 'slug')), @('Color', (Format-TagColorDisplay (Get-SafeProperty $result 'color'))), @('Description', (Get-SafeProperty $result 'description'))); caption = "Successfully created rackrole" } }
  return @{ tool = 'createRackRole'; data = $result }
}

function Invoke-DeleteRackRole {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteRackRoleId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching rackrole $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/rack-roles/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting rackrole $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/rack-roles/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'RackRole Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted rackrole $label" } }
  return @{ tool = 'deleteRackRole'; deleted = $true; data = $existing }
}
#endregion

#region Cables Tools
function Invoke-ListCables {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching cables...'
  $endpoint = 'dcim/cables/'
  $site = Get-Param $Params 'cableSiteFilter'
  $device = Get-Param $Params 'cableDeviceFilter'
  $qs = @()
  if ($site) { $qs += "site=$([uri]::EscapeDataString($site))" }
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Type', 'Status', 'Label', 'Side A', 'Side B', 'Length')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'type'), (Get-SafeNestedProperty $item 'status' 'label'), (Get-SafeProperty $item 'label'), '-', '-', (Get-SafeProperty $item 'length'))
  }
  Write-XY @{ table = @{ title = 'Cables'; header = $headers; rows = $rows; caption = "$resultCount cables found" } }
  Export-ListData -Title 'NetBox Cables' -Headers $headers -Rows $rows -Caption "$resultCount cables found" -BaseName 'netbox_cables' -Cwd $Cwd
  return @{ tool = 'listCables'; count = $resultCount; data = $results }
}

function Invoke-GetCableById {
  param($Params)
  $id = Get-Param $Params 'cableId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching cable $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/cables/$id/")
  Write-XY @{ table = @{ title = 'Cable Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Type', (Get-SafeProperty $result 'type')), @('Status', (Get-SafeNestedProperty $result 'status' 'label')), @('Label', (Get-SafeProperty $result 'label')), @('Length', (Get-SafeProperty $result 'length')), @('Length Unit', (Get-SafeNestedProperty $result 'length_unit' 'label')), @('Color', (Get-SafeProperty $result 'color')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Cable $id" } }
  return @{ tool = 'getCableById'; data = $result }
}

function Invoke-CreateCable {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newCableDeviceA'
  if (-not $nameVal) { throw 'Device A is required' }
  Write-XYProgress 0.4 "Creating cable $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newCableInterfaceA'
  if (-not $val) { throw 'Interface A is required' }
  if ($val) { $body.interface_a = $val }
  $val = Get-Param $Params 'newCableDeviceB'
  if (-not $val) { throw 'Device B is required' }
  if ($val) { $body.device_b = $val }
  $val = Get-Param $Params 'newCableInterfaceB'
  if (-not $val) { throw 'Interface B is required' }
  if ($val) { $body.interface_b = $val }
  $val = Get-Param $Params 'newCableType'
  if ($val) { $body.type = $val }
  $val = Get-Param $Params 'newCableStatus'
  if ($val) { $body.status = $val }
  $val = Get-Param $Params 'newCableLabel'
  if ($val) { $body.label = $val }
  $color = Get-Param $Params 'newCableColor'
  if ($color) { $body.color = ($color -replace '^#', '').ToLower() } else { $body.color = '9e9e9e' }
  $val = Get-Param $Params 'newCableLength'
  if ($val) { $body.length = [int]$val }
  $val = Get-Param $Params 'newCableLengthUnit'
  if ($val) { $body.length_unit = $val }
  $deviceB = Get-Param $Params 'newCableDeviceB'
  $interfaceB = Get-Param $Params 'newCableInterfaceB'
  if (-not $deviceB) { throw 'Device B is required' }
  if (-not $interfaceB) { throw 'Interface B is required' }
  $devAId = Resolve-NBDevice -Value $nameVal
  $devBId = Resolve-NBDevice -Value $deviceB
  # Resolve interfaces
  $ifAResp = Invoke-NetBoxAPI -Endpoint "dcim/interfaces/?device_id=$devAId&name=$([uri]::EscapeDataString($interfaceA))"
  $ifAResults = @($ifAResp.results)
  if ($ifAResults.Count -eq 0) { throw "Interface '$interfaceA' not found on device '$nameVal'." }
  $ifBResp = Invoke-NetBoxAPI -Endpoint "dcim/interfaces/?device_id=$devBId&name=$([uri]::EscapeDataString($interfaceB))"
  $ifBResults = @($ifBResp.results)
  if ($ifBResults.Count -eq 0) { throw "Interface '$interfaceB' not found on device '$deviceB'." }
  $body = @{}
  $body.a_terminations = @(@{ object_type = 'dcim.interface'; object_id = $ifAResults[0].id })
  $body.b_terminations = @(@{ object_type = 'dcim.interface'; object_id = $ifBResults[0].id })
  $cType = Get-Param $Params 'newCableType'; if ($cType) { $body.type = $cType }
  $cStatus = Get-Param $Params 'newCableStatus'; if ($cStatus) { $body.status = $cStatus } else { $body.status = 'connected' }
  $cLabel = Get-Param $Params 'newCableLabel'; if ($cLabel) { $body.label = $cLabel }
  $cColor = Get-Param $Params 'newCableColor'; if ($cColor) { $body.color = ($cColor -replace '^#', '').ToLower() }
  $cLength = Get-Param $Params 'newCableLength'; if ($cLength) { $body.length = [decimal]$cLength }
  $cLengthUnit = Get-Param $Params 'newCableLengthUnit'; if ($cLengthUnit) { $body.length_unit = $cLengthUnit }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/cables/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Cable Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Type', (Get-SafeProperty $result 'type')), @('Status', (Get-SafeNestedProperty $result 'status' 'label')), @('Label', (Get-SafeProperty $result 'label')), @('Length', (Get-SafeProperty $result 'length'))); caption = "Successfully created cable" } }
  return @{ tool = 'createCable'; data = $result }
}

function Invoke-DeleteCable {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteCableId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching cable $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/cables/$id/")
  $label = $existing.id
  Write-XYProgress 0.6 "Deleting cable $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/cables/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Cable Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id)); caption = "Successfully deleted cable $label" } }
  return @{ tool = 'deleteCable'; deleted = $true; data = $existing }
}
#endregion

#region Inventory Items Tools
function Invoke-ListInventoryItems {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching inventory items...'
  $endpoint = 'dcim/inventory-items/'
  $device = Get-Param $Params 'inventoryItemDeviceFilter'
  $name = Get-Param $Params 'inventoryItemNameFilter'
  $qs = @()
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($name) { $qs += "name=$([uri]::EscapeDataString($name))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Device', 'Role', 'Manufacturer', 'Part ID', 'Serial')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'role' 'name'), (Get-SafeNestedProperty $item 'manufacturer' 'name'), (Get-SafeProperty $item 'part_id'), (Get-SafeProperty $item 'serial'))
  }
  Write-XY @{ table = @{ title = 'Inventory Items'; header = $headers; rows = $rows; caption = "$resultCount inventory items found" } }
  Export-ListData -Title 'NetBox Inventory Items' -Headers $headers -Rows $rows -Caption "$resultCount inventory items found" -BaseName 'netbox_inventoryitems' -Cwd $Cwd
  return @{ tool = 'listInventoryItems'; count = $resultCount; data = $results }
}

function Invoke-GetInventoryItemById {
  param($Params)
  $id = Get-Param $Params 'inventoryItemId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching inventoryitem $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/inventory-items/$id/")
  Write-XY @{ table = @{ title = 'InventoryItem Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Role', (Get-SafeNestedProperty $result 'role' 'name')), @('Manufacturer', (Get-SafeNestedProperty $result 'manufacturer' 'name')), @('Part ID', (Get-SafeProperty $result 'part_id')), @('Serial', (Get-SafeProperty $result 'serial')), @('Description', (Get-SafeProperty $result 'description'))); caption = "InventoryItem $id" } }
  return @{ tool = 'getInventoryItemById'; data = $result }
}

function Invoke-GetInventoryItemByName {
  param($Params)
  $name = Get-Param $Params 'inventoryItemName'
  if (-not $name) { throw 'Item Name is required' }
  Write-XYProgress 0.4 "Searching inventory items for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/inventory-items/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No inventory items found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'InventoryItem Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Device', (Get-SafeNestedProperty $found[0] 'device' 'name')), @('Role', (Get-SafeNestedProperty $found[0] 'role' 'name')), @('Manufacturer', (Get-SafeNestedProperty $found[0] 'manufacturer' 'name')), @('Part ID', (Get-SafeProperty $found[0] 'part_id')), @('Serial', (Get-SafeProperty $found[0] 'serial')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "InventoryItem found" } }
    return @{ tool = 'getInventoryItemByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Device', 'Role', 'Manufacturer', 'Part ID', 'Serial')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'role' 'name'), (Get-SafeNestedProperty $item 'manufacturer' 'name'), (Get-SafeProperty $item 'part_id'), (Get-SafeProperty $item 'serial')) }
  Write-XY @{ table = @{ title = "Inventory Items matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) inventory items found" } }
  return @{ tool = 'getInventoryItemByName'; count = $found.Count; data = $found }
}

function Invoke-GetInventoryItemByDescription {
  param($Params)
  $description = Get-Param $Params 'inventoryItemDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching inventory items by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'dcim/inventory-items/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No inventory items found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Inventory Items matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) inventory items found" } }
  return @{ tool = 'getInventoryItemByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateInventoryItem {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newInventoryItemDevice'
  if (-not $nameVal) { throw 'Device is required' }
  Write-XYProgress 0.4 "Creating inventoryitem $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newInventoryItemName'
  if (-not $val) { throw 'Name is required' }
  if ($val) { $body.name = $val }
  $val = Get-Param $Params 'newInventoryItemRole'
  if ($val) { $body.role = Resolve-NBGeneric -Value $val -Endpoint 'dcim/inventory-item-roles/' -Label 'Role' }
  $val = Get-Param $Params 'newInventoryItemManufacturer'
  if ($val) { $body.manufacturer = Resolve-NBManufacturer -Value $val }
  $val = Get-Param $Params 'newInventoryItemPartId'
  if ($val) { $body.part_id = $val }
  $val = Get-Param $Params 'newInventoryItemSerial'
  if ($val) { $body.serial = $val }
  $val = Get-Param $Params 'newInventoryItemDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/inventory-items/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'InventoryItem Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Role', (Get-SafeNestedProperty $result 'role' 'name')), @('Manufacturer', (Get-SafeNestedProperty $result 'manufacturer' 'name'))); caption = "Successfully created inventoryitem" } }
  return @{ tool = 'createInventoryItem'; data = $result }
}

function Invoke-DeleteInventoryItem {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteInventoryItemId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching inventoryitem $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/inventory-items/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting inventoryitem $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/inventory-items/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'InventoryItem Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted inventoryitem $label" } }
  return @{ tool = 'deleteInventoryItem'; deleted = $true; data = $existing }
}
#endregion

#region Console Ports Tools
function Invoke-ListConsolePorts {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching console ports...'
  $endpoint = 'dcim/console-ports/'
  $device = Get-Param $Params 'consolePortDeviceFilter'
  $qs = @()
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Device', 'Type', 'Speed', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeNestedProperty $item 'speed' 'label'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Console Ports'; header = $headers; rows = $rows; caption = "$resultCount console ports found" } }
  Export-ListData -Title 'NetBox Console Ports' -Headers $headers -Rows $rows -Caption "$resultCount console ports found" -BaseName 'netbox_consoleports' -Cwd $Cwd
  return @{ tool = 'listConsolePorts'; count = $resultCount; data = $results }
}

function Invoke-GetConsolePortById {
  param($Params)
  $id = Get-Param $Params 'consolePortId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching consoleport $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/console-ports/$id/")
  Write-XY @{ table = @{ title = 'ConsolePort Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Speed', (Get-SafeNestedProperty $result 'speed' 'label')), @('Description', (Get-SafeProperty $result 'description'))); caption = "ConsolePort $id" } }
  return @{ tool = 'getConsolePortById'; data = $result }
}

function Invoke-GetConsolePortByName {
  param($Params)
  $name = Get-Param $Params 'consolePortName'
  if (-not $name) { throw 'Port Name is required' }
  Write-XYProgress 0.4 "Searching console ports for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/console-ports/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No console ports found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'ConsolePort Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Device', (Get-SafeNestedProperty $found[0] 'device' 'name')), @('Type', (Get-SafeNestedProperty $found[0] 'type' 'label')), @('Speed', (Get-SafeNestedProperty $found[0] 'speed' 'label')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "ConsolePort found" } }
    return @{ tool = 'getConsolePortByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Device', 'Type', 'Speed')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeNestedProperty $item 'speed' 'label')) }
  Write-XY @{ table = @{ title = "Console Ports matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) console ports found" } }
  return @{ tool = 'getConsolePortByName'; count = $found.Count; data = $found }
}

function Invoke-CreateConsolePort {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newConsolePortDevice'
  if (-not $nameVal) { throw 'Device is required' }
  Write-XYProgress 0.4 "Creating consoleport $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newConsolePortName'
  if (-not $val) { throw 'Name is required' }
  if ($val) { $body.name = $val }
  $val = Get-Param $Params 'newConsolePortType'
  if ($val) { $body.type = $val }
  $val = Get-Param $Params 'newConsolePortSpeed'
  if ($val) { $body.speed = $val }
  $val = Get-Param $Params 'newConsolePortDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/console-ports/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'ConsolePort Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Speed', (Get-SafeNestedProperty $result 'speed' 'label'))); caption = "Successfully created consoleport" } }
  return @{ tool = 'createConsolePort'; data = $result }
}

function Invoke-DeleteConsolePort {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteConsolePortId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching consoleport $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/console-ports/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting consoleport $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/console-ports/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'ConsolePort Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted consoleport $label" } }
  return @{ tool = 'deleteConsolePort'; deleted = $true; data = $existing }
}
#endregion

#region Console Server Ports Tools
function Invoke-ListConsoleServerPorts {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching console server ports...'
  $endpoint = 'dcim/console-server-ports/'
  $device = Get-Param $Params 'consoleServerPortDeviceFilter'
  $qs = @()
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Device', 'Type', 'Speed', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeNestedProperty $item 'speed' 'label'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Console Server Ports'; header = $headers; rows = $rows; caption = "$resultCount console server ports found" } }
  Export-ListData -Title 'NetBox Console Server Ports' -Headers $headers -Rows $rows -Caption "$resultCount console server ports found" -BaseName 'netbox_consoleserverports' -Cwd $Cwd
  return @{ tool = 'listConsoleServerPorts'; count = $resultCount; data = $results }
}

function Invoke-GetConsoleServerPortById {
  param($Params)
  $id = Get-Param $Params 'consoleServerPortId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching consoleserverport $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/console-server-ports/$id/")
  Write-XY @{ table = @{ title = 'ConsoleServerPort Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Speed', (Get-SafeNestedProperty $result 'speed' 'label')), @('Description', (Get-SafeProperty $result 'description'))); caption = "ConsoleServerPort $id" } }
  return @{ tool = 'getConsoleServerPortById'; data = $result }
}

function Invoke-GetConsoleServerPortByName {
  param($Params)
  $name = Get-Param $Params 'consoleServerPortName'
  if (-not $name) { throw 'Port Name is required' }
  Write-XYProgress 0.4 "Searching console server ports for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/console-server-ports/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No console server ports found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'ConsoleServerPort Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Device', (Get-SafeNestedProperty $found[0] 'device' 'name')), @('Type', (Get-SafeNestedProperty $found[0] 'type' 'label')), @('Speed', (Get-SafeNestedProperty $found[0] 'speed' 'label')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "ConsoleServerPort found" } }
    return @{ tool = 'getConsoleServerPortByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Device', 'Type', 'Speed')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeNestedProperty $item 'speed' 'label')) }
  Write-XY @{ table = @{ title = "Console Server Ports matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) console server ports found" } }
  return @{ tool = 'getConsoleServerPortByName'; count = $found.Count; data = $found }
}

function Invoke-CreateConsoleServerPort {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newConsoleServerPortDevice'
  if (-not $nameVal) { throw 'Device is required' }
  Write-XYProgress 0.4 "Creating consoleserverport $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newConsoleServerPortName'
  if (-not $val) { throw 'Name is required' }
  if ($val) { $body.name = $val }
  $val = Get-Param $Params 'newConsoleServerPortType'
  if ($val) { $body.type = $val }
  $val = Get-Param $Params 'newConsoleServerPortSpeed'
  if ($val) { $body.speed = $val }
  $val = Get-Param $Params 'newConsoleServerPortDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/console-server-ports/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'ConsoleServerPort Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Speed', (Get-SafeNestedProperty $result 'speed' 'label'))); caption = "Successfully created consoleserverport" } }
  return @{ tool = 'createConsoleServerPort'; data = $result }
}

function Invoke-DeleteConsoleServerPort {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteConsoleServerPortId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching consoleserverport $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/console-server-ports/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting consoleserverport $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/console-server-ports/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'ConsoleServerPort Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted consoleserverport $label" } }
  return @{ tool = 'deleteConsoleServerPort'; deleted = $true; data = $existing }
}
#endregion

#region Power Ports Tools
function Invoke-ListPowerPorts {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching power ports...'
  $endpoint = 'dcim/power-ports/'
  $device = Get-Param $Params 'powerPortDeviceFilter'
  $qs = @()
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Device', 'Type', 'Max Draw (W)', 'Allocated Draw (W)')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), '-', '-')
  }
  Write-XY @{ table = @{ title = 'Power Ports'; header = $headers; rows = $rows; caption = "$resultCount power ports found" } }
  Export-ListData -Title 'NetBox Power Ports' -Headers $headers -Rows $rows -Caption "$resultCount power ports found" -BaseName 'netbox_powerports' -Cwd $Cwd
  return @{ tool = 'listPowerPorts'; count = $resultCount; data = $results }
}

function Invoke-GetPowerPortById {
  param($Params)
  $id = Get-Param $Params 'powerPortId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching powerport $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/power-ports/$id/")
  Write-XY @{ table = @{ title = 'PowerPort Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Maximum Draw', (Get-SafeProperty $result 'maximum_draw')), @('Allocated Draw', (Get-SafeProperty $result 'allocated_draw')), @('Description', (Get-SafeProperty $result 'description'))); caption = "PowerPort $id" } }
  return @{ tool = 'getPowerPortById'; data = $result }
}

function Invoke-GetPowerPortByName {
  param($Params)
  $name = Get-Param $Params 'powerPortName'
  if (-not $name) { throw 'Port Name is required' }
  Write-XYProgress 0.4 "Searching power ports for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/power-ports/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No power ports found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'PowerPort Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Device', (Get-SafeNestedProperty $found[0] 'device' 'name')), @('Type', (Get-SafeNestedProperty $found[0] 'type' 'label')), @('Maximum Draw', (Get-SafeProperty $found[0] 'maximum_draw')), @('Allocated Draw', (Get-SafeProperty $found[0] 'allocated_draw')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "PowerPort found" } }
    return @{ tool = 'getPowerPortByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Device', 'Type')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label')) }
  Write-XY @{ table = @{ title = "Power Ports matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) power ports found" } }
  return @{ tool = 'getPowerPortByName'; count = $found.Count; data = $found }
}

function Invoke-CreatePowerPort {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newPowerPortDevice'
  if (-not $nameVal) { throw 'Device is required' }
  Write-XYProgress 0.4 "Creating powerport $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newPowerPortName'
  if (-not $val) { throw 'Name is required' }
  if ($val) { $body.name = $val }
  $val = Get-Param $Params 'newPowerPortType'
  if ($val) { $body.type = $val }
  $val = Get-Param $Params 'newPowerPortMaxDraw'
  if ($val) { $body.max_draw = [int]$val }
  $val = Get-Param $Params 'newPowerPortAllocatedDraw'
  if ($val) { $body.allocated_draw = [int]$val }
  $val = Get-Param $Params 'newPowerPortDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/power-ports/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'PowerPort Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Maximum Draw', (Get-SafeProperty $result 'maximum_draw'))); caption = "Successfully created powerport" } }
  return @{ tool = 'createPowerPort'; data = $result }
}

function Invoke-DeletePowerPort {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deletePowerPortId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching powerport $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/power-ports/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting powerport $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/power-ports/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'PowerPort Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted powerport $label" } }
  return @{ tool = 'deletePowerPort'; deleted = $true; data = $existing }
}
#endregion

#region Power Outlets Tools
function Invoke-ListPowerOutlets {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching power outlets...'
  $endpoint = 'dcim/power-outlets/'
  $device = Get-Param $Params 'powerOutletDeviceFilter'
  $qs = @()
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Device', 'Type', 'Power Port', 'Feed Leg')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeNestedProperty $item 'power_port' 'name'), (Get-SafeNestedProperty $item 'feed_leg' 'label'))
  }
  Write-XY @{ table = @{ title = 'Power Outlets'; header = $headers; rows = $rows; caption = "$resultCount power outlets found" } }
  Export-ListData -Title 'NetBox Power Outlets' -Headers $headers -Rows $rows -Caption "$resultCount power outlets found" -BaseName 'netbox_poweroutlets' -Cwd $Cwd
  return @{ tool = 'listPowerOutlets'; count = $resultCount; data = $results }
}

function Invoke-GetPowerOutletById {
  param($Params)
  $id = Get-Param $Params 'powerOutletId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching poweroutlet $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/power-outlets/$id/")
  Write-XY @{ table = @{ title = 'PowerOutlet Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Power Port', (Get-SafeNestedProperty $result 'power_port' 'name')), @('Feed Leg', (Get-SafeNestedProperty $result 'feed_leg' 'label')), @('Description', (Get-SafeProperty $result 'description'))); caption = "PowerOutlet $id" } }
  return @{ tool = 'getPowerOutletById'; data = $result }
}

function Invoke-GetPowerOutletByName {
  param($Params)
  $name = Get-Param $Params 'powerOutletName'
  if (-not $name) { throw 'Outlet Name is required' }
  Write-XYProgress 0.4 "Searching power outlets for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/power-outlets/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No power outlets found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'PowerOutlet Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Device', (Get-SafeNestedProperty $found[0] 'device' 'name')), @('Type', (Get-SafeNestedProperty $found[0] 'type' 'label')), @('Power Port', (Get-SafeNestedProperty $found[0] 'power_port' 'name')), @('Feed Leg', (Get-SafeNestedProperty $found[0] 'feed_leg' 'label')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "PowerOutlet found" } }
    return @{ tool = 'getPowerOutletByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Device', 'Type', 'Power Port', 'Feed Leg')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeNestedProperty $item 'power_port' 'name'), (Get-SafeNestedProperty $item 'feed_leg' 'label')) }
  Write-XY @{ table = @{ title = "Power Outlets matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) power outlets found" } }
  return @{ tool = 'getPowerOutletByName'; count = $found.Count; data = $found }
}

function Invoke-CreatePowerOutlet {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newPowerOutletDevice'
  if (-not $nameVal) { throw 'Device is required' }
  Write-XYProgress 0.4 "Creating poweroutlet $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newPowerOutletName'
  if (-not $val) { throw 'Name is required' }
  if ($val) { $body.name = $val }
  $val = Get-Param $Params 'newPowerOutletType'
  if ($val) { $body.type = $val }
  $val = Get-Param $Params 'newPowerOutletDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/power-outlets/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'PowerOutlet Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Power Port', (Get-SafeNestedProperty $result 'power_port' 'name'))); caption = "Successfully created poweroutlet" } }
  return @{ tool = 'createPowerOutlet'; data = $result }
}

function Invoke-DeletePowerOutlet {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deletePowerOutletId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching poweroutlet $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/power-outlets/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting poweroutlet $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/power-outlets/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'PowerOutlet Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted poweroutlet $label" } }
  return @{ tool = 'deletePowerOutlet'; deleted = $true; data = $existing }
}
#endregion

#region Power Panels Tools
function Invoke-ListPowerPanels {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching power panels...'
  $endpoint = 'dcim/power-panels/'
  $name = Get-Param $Params 'powerPanelNameFilter'
  $site = Get-Param $Params 'powerPanelSiteFilter'
  $qs = @()
  if ($name) { $qs += "name=$([uri]::EscapeDataString($name))" }
  if ($site) { $qs += "site=$([uri]::EscapeDataString($site))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Site', 'Location', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'site' 'name'), (Get-SafeNestedProperty $item 'location' 'name'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Power Panels'; header = $headers; rows = $rows; caption = "$resultCount power panels found" } }
  Export-ListData -Title 'NetBox Power Panels' -Headers $headers -Rows $rows -Caption "$resultCount power panels found" -BaseName 'netbox_powerpanels' -Cwd $Cwd
  return @{ tool = 'listPowerPanels'; count = $resultCount; data = $results }
}

function Invoke-GetPowerPanelById {
  param($Params)
  $id = Get-Param $Params 'powerPanelId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching powerpanel $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/power-panels/$id/")
  Write-XY @{ table = @{ title = 'PowerPanel Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Site', (Get-SafeNestedProperty $result 'site' 'name')), @('Location', (Get-SafeNestedProperty $result 'location' 'name')), @('Description', (Get-SafeProperty $result 'description'))); caption = "PowerPanel $id" } }
  return @{ tool = 'getPowerPanelById'; data = $result }
}

function Invoke-GetPowerPanelByName {
  param($Params)
  $name = Get-Param $Params 'powerPanelName'
  if (-not $name) { throw 'Panel Name is required' }
  Write-XYProgress 0.4 "Searching power panels for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/power-panels/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No power panels found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'PowerPanel Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Site', (Get-SafeNestedProperty $found[0] 'site' 'name')), @('Location', (Get-SafeNestedProperty $found[0] 'location' 'name')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "PowerPanel found" } }
    return @{ tool = 'getPowerPanelByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Site', 'Location')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'site' 'name'), (Get-SafeNestedProperty $item 'location' 'name')) }
  Write-XY @{ table = @{ title = "Power Panels matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) power panels found" } }
  return @{ tool = 'getPowerPanelByName'; count = $found.Count; data = $found }
}

function Invoke-GetPowerPanelByDescription {
  param($Params)
  $description = Get-Param $Params 'powerPanelDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching power panels by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'dcim/power-panels/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No power panels found with description matching '$description'." }
  $headers = @('ID', 'Name', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Power Panels matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) power panels found" } }
  return @{ tool = 'getPowerPanelByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreatePowerPanel {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newPowerPanelName'
  if (-not $nameVal) { throw 'Name is required' }
  Write-XYProgress 0.4 "Creating powerpanel $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newPowerPanelSite'
  if (-not $val) { throw 'Site is required' }
  if ($val) { $body.site = Resolve-NBSite -Value $val }
  $val = Get-Param $Params 'newPowerPanelLocation'
  if ($val) { $body.location = Resolve-NBGeneric -Value $val -Endpoint 'dcim/locations/' -Label 'Location' }
  $val = Get-Param $Params 'newPowerPanelDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/power-panels/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'PowerPanel Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Site', (Get-SafeNestedProperty $result 'site' 'name')), @('Location', (Get-SafeNestedProperty $result 'location' 'name')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Successfully created powerpanel" } }
  return @{ tool = 'createPowerPanel'; data = $result }
}

function Invoke-DeletePowerPanel {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deletePowerPanelId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching powerpanel $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/power-panels/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting powerpanel $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/power-panels/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'PowerPanel Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted powerpanel $label" } }
  return @{ tool = 'deletePowerPanel'; deleted = $true; data = $existing }
}
#endregion

#region Power Feeds Tools
function Invoke-ListPowerFeeds {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching power feeds...'
  $endpoint = 'dcim/power-feeds/'
  $name = Get-Param $Params 'powerFeedNameFilter'
  $qs = @()
  if ($name) { $qs += "name=$([uri]::EscapeDataString($name))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Power Panel', 'Rack', 'Status', 'Type', 'Voltage', 'Amperage')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'power_panel' 'name'), (Get-SafeNestedProperty $item 'rack' 'name'), (Get-SafeNestedProperty $item 'status' 'label'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeProperty $item 'voltage'), (Get-SafeProperty $item 'amperage'))
  }
  Write-XY @{ table = @{ title = 'Power Feeds'; header = $headers; rows = $rows; caption = "$resultCount power feeds found" } }
  Export-ListData -Title 'NetBox Power Feeds' -Headers $headers -Rows $rows -Caption "$resultCount power feeds found" -BaseName 'netbox_powerfeeds' -Cwd $Cwd
  return @{ tool = 'listPowerFeeds'; count = $resultCount; data = $results }
}

function Invoke-GetPowerFeedById {
  param($Params)
  $id = Get-Param $Params 'powerFeedId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching powerfeed $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/power-feeds/$id/")
  Write-XY @{ table = @{ title = 'PowerFeed Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Power Panel', (Get-SafeNestedProperty $result 'power_panel' 'name')), @('Rack', (Get-SafeNestedProperty $result 'rack' 'name')), @('Status', (Get-SafeNestedProperty $result 'status' 'label')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Supply', (Get-SafeNestedProperty $result 'supply' 'label')), @('Phase', (Get-SafeNestedProperty $result 'phase' 'label')), @('Voltage', (Get-SafeProperty $result 'voltage')), @('Amperage', (Get-SafeProperty $result 'amperage')), @('Max Utilization', (Get-SafeProperty $result 'max_utilization'))); caption = "PowerFeed $id" } }
  return @{ tool = 'getPowerFeedById'; data = $result }
}

function Invoke-GetPowerFeedByName {
  param($Params)
  $name = Get-Param $Params 'powerFeedName'
  if (-not $name) { throw 'Feed Name is required' }
  Write-XYProgress 0.4 "Searching power feeds for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/power-feeds/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No power feeds found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'PowerFeed Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Power Panel', (Get-SafeNestedProperty $found[0] 'power_panel' 'name')), @('Rack', (Get-SafeNestedProperty $found[0] 'rack' 'name')), @('Status', (Get-SafeNestedProperty $found[0] 'status' 'label')), @('Type', (Get-SafeNestedProperty $found[0] 'type' 'label')), @('Supply', (Get-SafeNestedProperty $found[0] 'supply' 'label')), @('Phase', (Get-SafeNestedProperty $found[0] 'phase' 'label')), @('Voltage', (Get-SafeProperty $found[0] 'voltage')), @('Amperage', (Get-SafeProperty $found[0] 'amperage')), @('Max Utilization', (Get-SafeProperty $found[0] 'max_utilization'))); caption = "PowerFeed found" } }
    return @{ tool = 'getPowerFeedByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Power Panel', 'Rack', 'Status', 'Type', 'Voltage', 'Amperage')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'power_panel' 'name'), (Get-SafeNestedProperty $item 'rack' 'name'), (Get-SafeNestedProperty $item 'status' 'label'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeProperty $item 'voltage'), (Get-SafeProperty $item 'amperage')) }
  Write-XY @{ table = @{ title = "Power Feeds matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) power feeds found" } }
  return @{ tool = 'getPowerFeedByName'; count = $found.Count; data = $found }
}

function Invoke-CreatePowerFeed {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newPowerFeedPowerPanel'
  if (-not $nameVal) { throw 'Power Panel is required' }
  Write-XYProgress 0.4 "Creating powerfeed $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newPowerFeedName'
  if (-not $val) { throw 'Name is required' }
  if ($val) { $body.name = $val }
  $val = Get-Param $Params 'newPowerFeedRack'
  if ($val) { $body.rack = Resolve-NBRack -Value $val }
  $val = Get-Param $Params 'newPowerFeedStatus'
  if ($val) { $body.status = $val }
  $val = Get-Param $Params 'newPowerFeedType'
  if ($val) { $body.type = $val }
  $val = Get-Param $Params 'newPowerFeedVoltage'
  if ($val) { $body.voltage = [int]$val }
  $val = Get-Param $Params 'newPowerFeedAmperage'
  if ($val) { $body.amperage = [int]$val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/power-feeds/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'PowerFeed Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Power Panel', (Get-SafeNestedProperty $result 'power_panel' 'name')), @('Rack', (Get-SafeNestedProperty $result 'rack' 'name')), @('Status', (Get-SafeNestedProperty $result 'status' 'label'))); caption = "Successfully created powerfeed" } }
  return @{ tool = 'createPowerFeed'; data = $result }
}

function Invoke-DeletePowerFeed {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deletePowerFeedId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching powerfeed $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/power-feeds/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting powerfeed $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/power-feeds/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'PowerFeed Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted powerfeed $label" } }
  return @{ tool = 'deletePowerFeed'; deleted = $true; data = $existing }
}
#endregion

#region Front Ports Tools
function Invoke-ListFrontPorts {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching front ports...'
  $endpoint = 'dcim/front-ports/'
  $device = Get-Param $Params 'frontPortDeviceFilter'
  $qs = @()
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Device', 'Type', 'Rear Port', 'Rear Port Position')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeNestedProperty $item 'rear_port' 'name'), (Get-SafeProperty $item 'rear_port_position'))
  }
  Write-XY @{ table = @{ title = 'Front Ports'; header = $headers; rows = $rows; caption = "$resultCount front ports found" } }
  Export-ListData -Title 'NetBox Front Ports' -Headers $headers -Rows $rows -Caption "$resultCount front ports found" -BaseName 'netbox_frontports' -Cwd $Cwd
  return @{ tool = 'listFrontPorts'; count = $resultCount; data = $results }
}

function Invoke-GetFrontPortById {
  param($Params)
  $id = Get-Param $Params 'frontPortId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching frontport $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/front-ports/$id/")
  Write-XY @{ table = @{ title = 'FrontPort Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Rear Port', (Get-SafeNestedProperty $result 'rear_port' 'name')), @('Rear Port Position', (Get-SafeProperty $result 'rear_port_position')), @('Description', (Get-SafeProperty $result 'description'))); caption = "FrontPort $id" } }
  return @{ tool = 'getFrontPortById'; data = $result }
}

function Invoke-GetFrontPortByName {
  param($Params)
  $name = Get-Param $Params 'frontPortName'
  if (-not $name) { throw 'Port Name is required' }
  Write-XYProgress 0.4 "Searching front ports for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/front-ports/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No front ports found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'FrontPort Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Device', (Get-SafeNestedProperty $found[0] 'device' 'name')), @('Type', (Get-SafeNestedProperty $found[0] 'type' 'label')), @('Rear Port', (Get-SafeNestedProperty $found[0] 'rear_port' 'name')), @('Rear Port Position', (Get-SafeProperty $found[0] 'rear_port_position')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "FrontPort found" } }
    return @{ tool = 'getFrontPortByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Device', 'Type', 'Rear Port', 'Rear Port Position')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeNestedProperty $item 'rear_port' 'name'), (Get-SafeProperty $item 'rear_port_position')) }
  Write-XY @{ table = @{ title = "Front Ports matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) front ports found" } }
  return @{ tool = 'getFrontPortByName'; count = $found.Count; data = $found }
}

function Invoke-CreateFrontPort {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newFrontPortDevice'
  if (-not $nameVal) { throw 'Device is required' }
  Write-XYProgress 0.4 "Creating frontport $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newFrontPortName'
  if (-not $val) { throw 'Name is required' }
  if ($val) { $body.name = $val }
  $val = Get-Param $Params 'newFrontPortType'
  if ($val) { $body.type = $val }
  $val = Get-Param $Params 'newFrontPortRearPort'
  if (-not $val) { throw 'Rear Port is required' }
  if ($val) { $body.rear_port = $val }
  $val = Get-Param $Params 'newFrontPortRearPortPosition'
  if ($val) { $body.rear_port_position = [int]$val }
  $val = Get-Param $Params 'newFrontPortDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/front-ports/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'FrontPort Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Rear Port', (Get-SafeNestedProperty $result 'rear_port' 'name'))); caption = "Successfully created frontport" } }
  return @{ tool = 'createFrontPort'; data = $result }
}

function Invoke-DeleteFrontPort {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteFrontPortId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching frontport $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/front-ports/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting frontport $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/front-ports/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'FrontPort Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted frontport $label" } }
  return @{ tool = 'deleteFrontPort'; deleted = $true; data = $existing }
}
#endregion

#region Rear Ports Tools
function Invoke-ListRearPorts {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching rear ports...'
  $endpoint = 'dcim/rear-ports/'
  $device = Get-Param $Params 'rearPortDeviceFilter'
  $qs = @()
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Device', 'Type', 'Positions', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeProperty $item 'positions'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Rear Ports'; header = $headers; rows = $rows; caption = "$resultCount rear ports found" } }
  Export-ListData -Title 'NetBox Rear Ports' -Headers $headers -Rows $rows -Caption "$resultCount rear ports found" -BaseName 'netbox_rearports' -Cwd $Cwd
  return @{ tool = 'listRearPorts'; count = $resultCount; data = $results }
}

function Invoke-GetRearPortById {
  param($Params)
  $id = Get-Param $Params 'rearPortId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching rearport $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/rear-ports/$id/")
  Write-XY @{ table = @{ title = 'RearPort Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Positions', (Get-SafeProperty $result 'positions')), @('Description', (Get-SafeProperty $result 'description'))); caption = "RearPort $id" } }
  return @{ tool = 'getRearPortById'; data = $result }
}

function Invoke-GetRearPortByName {
  param($Params)
  $name = Get-Param $Params 'rearPortName'
  if (-not $name) { throw 'Port Name is required' }
  Write-XYProgress 0.4 "Searching rear ports for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/rear-ports/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No rear ports found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'RearPort Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Device', (Get-SafeNestedProperty $found[0] 'device' 'name')), @('Type', (Get-SafeNestedProperty $found[0] 'type' 'label')), @('Positions', (Get-SafeProperty $found[0] 'positions')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "RearPort found" } }
    return @{ tool = 'getRearPortByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Device', 'Type', 'Positions')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'type' 'label'), (Get-SafeProperty $item 'positions')) }
  Write-XY @{ table = @{ title = "Rear Ports matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) rear ports found" } }
  return @{ tool = 'getRearPortByName'; count = $found.Count; data = $found }
}

function Invoke-CreateRearPort {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newRearPortDevice'
  if (-not $nameVal) { throw 'Device is required' }
  Write-XYProgress 0.4 "Creating rearport $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newRearPortName'
  if (-not $val) { throw 'Name is required' }
  if ($val) { $body.name = $val }
  $val = Get-Param $Params 'newRearPortType'
  if ($val) { $body.type = $val }
  $val = Get-Param $Params 'newRearPortPositions'
  if ($val) { $body.positions = [int]$val }
  $val = Get-Param $Params 'newRearPortDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/rear-ports/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'RearPort Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Type', (Get-SafeNestedProperty $result 'type' 'label')), @('Positions', (Get-SafeProperty $result 'positions'))); caption = "Successfully created rearport" } }
  return @{ tool = 'createRearPort'; data = $result }
}

function Invoke-DeleteRearPort {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteRearPortId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching rearport $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/rear-ports/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting rearport $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/rear-ports/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'RearPort Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted rearport $label" } }
  return @{ tool = 'deleteRearPort'; deleted = $true; data = $existing }
}
#endregion

#region Device Bays Tools
function Invoke-ListDeviceBays {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching device bays...'
  $endpoint = 'dcim/device-bays/'
  $device = Get-Param $Params 'deviceBayDeviceFilter'
  $qs = @()
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Device', 'Installed Device', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'installed_device' 'name'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Device Bays'; header = $headers; rows = $rows; caption = "$resultCount device bays found" } }
  Export-ListData -Title 'NetBox Device Bays' -Headers $headers -Rows $rows -Caption "$resultCount device bays found" -BaseName 'netbox_devicebays' -Cwd $Cwd
  return @{ tool = 'listDeviceBays'; count = $resultCount; data = $results }
}

function Invoke-GetDeviceBayById {
  param($Params)
  $id = Get-Param $Params 'deviceBayId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching devicebay $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/device-bays/$id/")
  Write-XY @{ table = @{ title = 'DeviceBay Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Installed Device', (Get-SafeNestedProperty $result 'installed_device' 'name')), @('Description', (Get-SafeProperty $result 'description'))); caption = "DeviceBay $id" } }
  return @{ tool = 'getDeviceBayById'; data = $result }
}

function Invoke-GetDeviceBayByName {
  param($Params)
  $name = Get-Param $Params 'deviceBayName'
  if (-not $name) { throw 'Bay Name is required' }
  Write-XYProgress 0.4 "Searching device bays for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/device-bays/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No device bays found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'DeviceBay Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Device', (Get-SafeNestedProperty $found[0] 'device' 'name')), @('Installed Device', (Get-SafeNestedProperty $found[0] 'installed_device' 'name')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "DeviceBay found" } }
    return @{ tool = 'getDeviceBayByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Device', 'Installed Device')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'installed_device' 'name')) }
  Write-XY @{ table = @{ title = "Device Bays matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) device bays found" } }
  return @{ tool = 'getDeviceBayByName'; count = $found.Count; data = $found }
}

function Invoke-CreateDeviceBay {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newDeviceBayDevice'
  if (-not $nameVal) { throw 'Device is required' }
  Write-XYProgress 0.4 "Creating devicebay $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newDeviceBayName'
  if (-not $val) { throw 'Name is required' }
  if ($val) { $body.name = $val }
  $val = Get-Param $Params 'newDeviceBayDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/device-bays/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'DeviceBay Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Installed Device', (Get-SafeNestedProperty $result 'installed_device' 'name')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Successfully created devicebay" } }
  return @{ tool = 'createDeviceBay'; data = $result }
}

function Invoke-DeleteDeviceBay {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteDeviceBayId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching devicebay $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/device-bays/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting devicebay $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/device-bays/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'DeviceBay Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted devicebay $label" } }
  return @{ tool = 'deleteDeviceBay'; deleted = $true; data = $existing }
}
#endregion

#region Module Types Tools
function Invoke-ListModuleTypes {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching module types...'
  $endpoint = 'dcim/module-types/'
  $manufacturer = Get-Param $Params 'moduleTypeManufacturerFilter'
  $qs = @()
  if ($manufacturer) { $qs += "manufacturer=$([uri]::EscapeDataString($manufacturer))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Manufacturer', 'Model', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeNestedProperty $item 'manufacturer' 'name'), (Get-SafeProperty $item 'model'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Module Types'; header = $headers; rows = $rows; caption = "$resultCount module types found" } }
  Export-ListData -Title 'NetBox Module Types' -Headers $headers -Rows $rows -Caption "$resultCount module types found" -BaseName 'netbox_moduletypes' -Cwd $Cwd
  return @{ tool = 'listModuleTypes'; count = $resultCount; data = $results }
}

function Invoke-GetModuleTypeById {
  param($Params)
  $id = Get-Param $Params 'moduleTypeId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching moduletype $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/module-types/$id/")
  Write-XY @{ table = @{ title = 'ModuleType Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Manufacturer', (Get-SafeNestedProperty $result 'manufacturer' 'name')), @('Model', (Get-SafeProperty $result 'model')), @('Description', (Get-SafeProperty $result 'description'))); caption = "ModuleType $id" } }
  return @{ tool = 'getModuleTypeById'; data = $result }
}

function Invoke-GetModuleTypeByModel {
  param($Params)
  $model = Get-Param $Params 'moduleTypeModel'
  if (-not $model) { throw 'Model is required' }
  Write-XYProgress 0.4 "Searching module types for '$model'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/module-types/?model__ic=$([uri]::EscapeDataString($model))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No module types found matching '$model'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'ModuleType Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Manufacturer', (Get-SafeNestedProperty $found[0] 'manufacturer' 'name')), @('Model', (Get-SafeProperty $found[0] 'model')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "ModuleType found" } }
    return @{ tool = 'getModuleTypeByModel'; data = $found[0] }
  }
  $headers = @('ID', 'Manufacturer', 'Model')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeNestedProperty $item 'manufacturer' 'name'), (Get-SafeProperty $item 'model')) }
  Write-XY @{ table = @{ title = "Module Types matching '$model'"; header = $headers; rows = $rows; caption = "$($found.Count) module types found" } }
  return @{ tool = 'getModuleTypeByModel'; count = $found.Count; data = $found }
}

function Invoke-GetModuleTypeByDescription {
  param($Params)
  $description = Get-Param $Params 'moduleTypeDescription'
  if (-not $description) { throw 'Description is required' }
  Write-XYProgress 0.4 "Searching module types by description..."
  $response = Invoke-NetBoxAPI -Endpoint 'dcim/module-types/?limit=1000'
  $found = @($response.results | Where-Object { $_.description -like "*$description*" })
  if ($found.Count -eq 0) { throw "No module types found with description matching '$description'." }
  $headers = @('ID', 'Model', 'Description')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'model'), (Get-SafeProperty $item 'description')) }
  Write-XY @{ table = @{ title = "Module Types matching description '$description'"; header = $headers; rows = $rows; caption = "$($found.Count) module types found" } }
  return @{ tool = 'getModuleTypeByDescription'; count = $found.Count; data = $found }
}

function Invoke-CreateModuleType {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newModuleTypeManufacturer'
  if (-not $nameVal) { throw 'Manufacturer is required' }
  Write-XYProgress 0.4 "Creating moduletype $nameVal..."
  $body = @{ model = $nameVal }
  $val = Get-Param $Params 'newModuleTypeModel'
  if (-not $val) { throw 'Model is required' }
  if ($val) { $body.model = $val }
  $val = Get-Param $Params 'newModuleTypeDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/module-types/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'ModuleType Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Manufacturer', (Get-SafeNestedProperty $result 'manufacturer' 'name')), @('Model', (Get-SafeProperty $result 'model')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Successfully created moduletype" } }
  return @{ tool = 'createModuleType'; data = $result }
}

function Invoke-DeleteModuleType {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteModuleTypeId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching moduletype $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/module-types/$id/")
  $label = Get-SafeProperty $existing 'model'
  Write-XYProgress 0.6 "Deleting moduletype $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/module-types/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'ModuleType Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Model', $label)); caption = "Successfully deleted moduletype $label" } }
  return @{ tool = 'deleteModuleType'; deleted = $true; data = $existing }
}
#endregion

#region Modules Tools
function Invoke-ListModules {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching modules...'
  $endpoint = 'dcim/modules/'
  $device = Get-Param $Params 'moduleDeviceFilter'
  $qs = @()
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Device', 'Module Bay', 'Module Type', 'Serial', 'Status')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeNestedProperty $item 'module_bay' 'name'), (Get-SafeNestedProperty $item 'module_type' 'display'), (Get-SafeProperty $item 'serial'), (Get-SafeNestedProperty $item 'status' 'label'))
  }
  Write-XY @{ table = @{ title = 'Modules'; header = $headers; rows = $rows; caption = "$resultCount modules found" } }
  Export-ListData -Title 'NetBox Modules' -Headers $headers -Rows $rows -Caption "$resultCount modules found" -BaseName 'netbox_modules' -Cwd $Cwd
  return @{ tool = 'listModules'; count = $resultCount; data = $results }
}

function Invoke-GetModuleById {
  param($Params)
  $id = Get-Param $Params 'moduleId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching module $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/modules/$id/")
  Write-XY @{ table = @{ title = 'Module Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Module Bay', (Get-SafeNestedProperty $result 'module_bay' 'name')), @('Module Type', (Get-SafeNestedProperty $result 'module_type' 'display')), @('Serial', (Get-SafeProperty $result 'serial')), @('Status', (Get-SafeNestedProperty $result 'status' 'label'))); caption = "Module $id" } }
  return @{ tool = 'getModuleById'; data = $result }
}

function Invoke-CreateModule {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newModuleDevice'
  if (-not $nameVal) { throw 'Device is required' }
  Write-XYProgress 0.4 "Creating module $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newModuleModuleBay'
  if (-not $val) { throw 'Module Bay is required' }
  if ($val) { $body.module_bay = Resolve-NBGeneric -Value $val -Endpoint 'dcim/module-bays/' -Label 'Module Bay' }
  $val = Get-Param $Params 'newModuleModuleType'
  if (-not $val) { throw 'Module Type is required' }
  if ($val) { $body.module_type = Resolve-NBGeneric -Value $val -Endpoint 'dcim/module-types/' -Label 'Module Type' }
  $val = Get-Param $Params 'newModuleSerial'
  if ($val) { $body.serial = $val }
  $val = Get-Param $Params 'newModuleStatus'
  if ($val) { $body.status = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/modules/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'Module Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Module Bay', (Get-SafeNestedProperty $result 'module_bay' 'name')), @('Module Type', (Get-SafeNestedProperty $result 'module_type' 'display')), @('Serial', (Get-SafeProperty $result 'serial'))); caption = "Successfully created module" } }
  return @{ tool = 'createModule'; data = $result }
}

function Invoke-DeleteModule {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteModuleId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching module $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/modules/$id/")
  $label = $existing.id
  Write-XYProgress 0.6 "Deleting module $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/modules/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'Module Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id)); caption = "Successfully deleted module $label" } }
  return @{ tool = 'deleteModule'; deleted = $true; data = $existing }
}
#endregion

#region Module Bays Tools
function Invoke-ListModuleBays {
  param($Params, [string]$Cwd)
  Write-XYProgress 0.4 'Fetching module bays...'
  $endpoint = 'dcim/module-bays/'
  $device = Get-Param $Params 'moduleBayDeviceFilter'
  $qs = @()
  if ($device) { $qs += "device=$([uri]::EscapeDataString($device))" }
  if ($qs.Count -gt 0) { $endpoint += '?' + ($qs -join '&') }
  $response = Invoke-NetBoxAPI -Endpoint $endpoint
  $results = @($response.results); $resultCount = $results.Count
  $headers = @('ID', 'Name', 'Device', 'Position', 'Description')
  $rows = @(); foreach ($item in $results) {
    $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeProperty $item 'position'), (Get-SafeProperty $item 'description'))
  }
  Write-XY @{ table = @{ title = 'Module Bays'; header = $headers; rows = $rows; caption = "$resultCount module bays found" } }
  Export-ListData -Title 'NetBox Module Bays' -Headers $headers -Rows $rows -Caption "$resultCount module bays found" -BaseName 'netbox_modulebays' -Cwd $Cwd
  return @{ tool = 'listModuleBays'; count = $resultCount; data = $results }
}

function Invoke-GetModuleBayById {
  param($Params)
  $id = Get-Param $Params 'moduleBayId'
  if (-not $id) { throw 'NetBox ID is required' }
  Write-XYProgress 0.4 "Fetching modulebay $id..."
  $result = (Invoke-NetBoxAPI -Endpoint "dcim/module-bays/$id/")
  Write-XY @{ table = @{ title = 'ModuleBay Details'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Position', (Get-SafeProperty $result 'position')), @('Description', (Get-SafeProperty $result 'description'))); caption = "ModuleBay $id" } }
  return @{ tool = 'getModuleBayById'; data = $result }
}

function Invoke-GetModuleBayByName {
  param($Params)
  $name = Get-Param $Params 'moduleBayName'
  if (-not $name) { throw 'Bay Name is required' }
  Write-XYProgress 0.4 "Searching module bays for '$name'..."
  $response = Invoke-NetBoxAPI -Endpoint "dcim/module-bays/?name__ic=$([uri]::EscapeDataString($name))"
  $found = @($response.results)
  if ($found.Count -eq 0) { throw "No module bays found matching '$name'." }
  if ($found.Count -eq 1) {
    Write-XY @{ table = @{ title = 'ModuleBay Details'; header = @('Property', 'Value'); rows = @(@('ID', $found[0].id), @('Name', (Get-SafeProperty $found[0] 'name')), @('Device', (Get-SafeNestedProperty $found[0] 'device' 'name')), @('Position', (Get-SafeProperty $found[0] 'position')), @('Description', (Get-SafeProperty $found[0] 'description'))); caption = "ModuleBay found" } }
    return @{ tool = 'getModuleBayByName'; data = $found[0] }
  }
  $headers = @('ID', 'Name', 'Device', 'Position')
  $rows = @(); foreach ($item in $found) { $rows += ,@($item.id, (Get-SafeProperty $item 'name'), (Get-SafeNestedProperty $item 'device' 'name'), (Get-SafeProperty $item 'position')) }
  Write-XY @{ table = @{ title = "Module Bays matching '$name'"; header = $headers; rows = $rows; caption = "$($found.Count) module bays found" } }
  return @{ tool = 'getModuleBayByName'; count = $found.Count; data = $found }
}

function Invoke-CreateModuleBay {
  param($Params, $JobInput)
  $nameVal = Get-InputValue $Params $JobInput 'newModuleBayDevice'
  if (-not $nameVal) { throw 'Device is required' }
  Write-XYProgress 0.4 "Creating modulebay $nameVal..."
  $body = @{ name = $nameVal }
  $val = Get-Param $Params 'newModuleBayName'
  if (-not $val) { throw 'Name is required' }
  if ($val) { $body.name = $val }
  $val = Get-Param $Params 'newModuleBayPosition'
  if ($val) { $body.position = [int]$val }
  $val = Get-Param $Params 'newModuleBayDescription'
  if ($val) { $body.description = $val }
  $result = Invoke-NetBoxAPI -Endpoint 'dcim/module-bays/' -Method 'POST' -Body $body
  Write-XY @{ table = @{ title = 'ModuleBay Created'; header = @('Property', 'Value'); rows = @(@('ID', $result.id), @('Name', (Get-SafeProperty $result 'name')), @('Device', (Get-SafeNestedProperty $result 'device' 'name')), @('Position', (Get-SafeProperty $result 'position')), @('Description', (Get-SafeProperty $result 'description'))); caption = "Successfully created modulebay" } }
  return @{ tool = 'createModuleBay'; data = $result }
}

function Invoke-DeleteModuleBay {
  param($Params, $JobInput)
  $id = Get-InputValue $Params $JobInput 'deleteModuleBayId'
  if (-not $id) { throw 'NetBox ID is required' }
  if ($id -notmatch '^\d+$') { throw "Invalid NetBox ID: '$id'. Must be a numeric value." }
  Write-XYProgress 0.3 "Fetching modulebay $id..."
  $existing = (Invoke-NetBoxAPI -Endpoint "dcim/module-bays/$id/")
  $label = Get-SafeProperty $existing 'name'
  Write-XYProgress 0.6 "Deleting modulebay $label..."
  Invoke-NetBoxAPI -Endpoint "dcim/module-bays/$id/" -Method 'DELETE'
  Write-XY @{ table = @{ title = 'ModuleBay Deleted'; header = @('Property', 'Value'); rows = @(@('ID', $existing.id), @('Name', $label)); caption = "Successfully deleted modulebay $label" } }
  return @{ tool = 'deleteModuleBay'; deleted = $true; data = $existing }
}
#endregion


#region Main Entry Point
try {
  $job = Read-JobFromStdin
  $params = $job.params
  $secrets = $job.secrets
  $tool = if ($params.PSObject.Properties.Name -contains 'tool') { $params.tool } else { 'listSites' }
  $jobInput = if ($job.PSObject.Properties.Name -contains 'input') { $job.input } else { $null }
  $cwd = if ($job.PSObject.Properties.Name -contains 'cwd') { [string]$job.cwd } else { (Get-Location).Path }
  
  # Get credentials from secrets
  $netboxUrl = $secrets.NETBOX_URL
  $netboxToken = $secrets.NETBOX_API_TOKEN
  
  if (-not $netboxUrl) { throw 'NETBOX_URL secret is required' }
  if (-not $netboxToken) { throw 'NETBOX_API_TOKEN secret is required' }
  
  # Connect to NetBox
  Connect-NetBox -Url $netboxUrl -Token $netboxToken
  
  Write-XYProgress 0.35 "Executing $tool..."
  
  # Route to appropriate tool function
  $result = switch ($tool) {
    # Sites
    'listSites'              { Invoke-ListSites -Params $params -Cwd $cwd }
    'getSiteById'            { Invoke-GetSiteById -Params $params }
    'getSiteByName'          { Invoke-GetSiteByName -Params $params }
    'getSiteByDescription'   { Invoke-GetSiteByDescription -Params $params }
    'createSite'             { Invoke-CreateSite -Params $params -JobInput $jobInput }
    'deleteSite'             { Invoke-DeleteSite -Params $params -JobInput $jobInput }
    # Devices
    'listDevices'            { Invoke-ListDevices -Params $params -Cwd $cwd }
    'getDeviceById'          { Invoke-GetDeviceById -Params $params }
    'getDeviceByName'        { Invoke-GetDeviceByName -Params $params }
    'getDeviceByDescription' { Invoke-GetDeviceByDescription -Params $params }
    'createDevice'           { Invoke-CreateDevice -Params $params -JobInput $jobInput }
    'deleteDevice'           { Invoke-DeleteDevice -Params $params -JobInput $jobInput }
    # Racks
    'listRacks'              { Invoke-ListRacks -Params $params -Cwd $cwd }
    'getRackById'            { Invoke-GetRackById -Params $params }
    'getRackByName'          { Invoke-GetRackByName -Params $params }
    'getRackByDescription'   { Invoke-GetRackByDescription -Params $params }
    'createRack'             { Invoke-CreateRack -Params $params -JobInput $jobInput }
    'deleteRack'             { Invoke-DeleteRack -Params $params -JobInput $jobInput }
    # Interfaces
    'listInterfaces'              { Invoke-ListInterfaces -Params $params -Cwd $cwd }
    'getInterfaceById'            { Invoke-GetInterfaceById -Params $params }
    'getInterfaceByName'          { Invoke-GetInterfaceByName -Params $params }
    'getInterfaceByDescription'   { Invoke-GetInterfaceByDescription -Params $params }
    'createInterface'             { Invoke-CreateInterface -Params $params -JobInput $jobInput }
    'deleteInterface'             { Invoke-DeleteInterface -Params $params -JobInput $jobInput }
    # Manufacturers
    'listManufacturers'            { Invoke-ListManufacturers -Params $params -Cwd $cwd }
    'getManufacturerById'          { Invoke-GetManufacturerById -Params $params }
    'getManufacturerByName'        { Invoke-GetManufacturerByName -Params $params }
    'getManufacturerByDescription' { Invoke-GetManufacturerByDescription -Params $params }
    'createManufacturer'           { Invoke-CreateManufacturer -Params $params -JobInput $jobInput }
    'deleteManufacturer'           { Invoke-DeleteManufacturer -Params $params -JobInput $jobInput }
    # Device Types
    'listDeviceTypes'              { Invoke-ListDeviceTypes -Params $params -Cwd $cwd }
    'getDeviceTypeById'            { Invoke-GetDeviceTypeById -Params $params }
    'getDeviceTypeByModel'         { Invoke-GetDeviceTypeByModel -Params $params }
    'getDeviceTypeByDescription'   { Invoke-GetDeviceTypeByDescription -Params $params }
    'createDeviceType'             { Invoke-CreateDeviceType -Params $params -JobInput $jobInput }
    'deleteDeviceType'             { Invoke-DeleteDeviceType -Params $params -JobInput $jobInput }
    # Platforms
    'listPlatforms'                { Invoke-ListPlatforms -Params $params -Cwd $cwd }
    'getPlatformById'              { Invoke-GetPlatformById -Params $params }
    'getPlatformByName'            { Invoke-GetPlatformByName -Params $params }
    'getPlatformByDescription'     { Invoke-GetPlatformByDescription -Params $params }
    'createPlatform'               { Invoke-CreatePlatform -Params $params -JobInput $jobInput }
    'deletePlatform'               { Invoke-DeletePlatform -Params $params -JobInput $jobInput }
    # Contacts
    'listContacts'                 { Invoke-ListContacts -Params $params -Cwd $cwd }
    'getContactById'               { Invoke-GetContactById -Params $params }
    'getContactByName'             { Invoke-GetContactByName -Params $params }
    'getContactByDescription'      { Invoke-GetContactByDescription -Params $params }
    'createContact'                { Invoke-CreateContact -Params $params -JobInput $jobInput }
    'deleteContact'                { Invoke-DeleteContact -Params $params -JobInput $jobInput }
    # Contact Roles
    'listContactRoles'             { Invoke-ListContactRoles -Params $params -Cwd $cwd }
    'getContactRoleById'           { Invoke-GetContactRoleById -Params $params }
    'getContactRoleByName'         { Invoke-GetContactRoleByName -Params $params }
    'getContactRoleByDescription'  { Invoke-GetContactRoleByDescription -Params $params }
    'createContactRole'            { Invoke-CreateContactRole -Params $params -JobInput $jobInput }
    'deleteContactRole'            { Invoke-DeleteContactRole -Params $params -JobInput $jobInput }
    # Contact Groups
    'listContactGroups'            { Invoke-ListContactGroups -Params $params -Cwd $cwd }
    'getContactGroupById'          { Invoke-GetContactGroupById -Params $params }
    'getContactGroupByName'        { Invoke-GetContactGroupByName -Params $params }
    'getContactGroupByDescription' { Invoke-GetContactGroupByDescription -Params $params }
    'createContactGroup'           { Invoke-CreateContactGroup -Params $params -JobInput $jobInput }
    'deleteContactGroup'           { Invoke-DeleteContactGroup -Params $params -JobInput $jobInput }
    # Contact Assignments
    'listContactAssignments'       { Invoke-ListContactAssignments -Params $params -Cwd $cwd }
    'getContactAssignmentById'     { Invoke-GetContactAssignmentById -Params $params }
    'createContactAssignment'      { Invoke-CreateContactAssignment -Params $params -JobInput $jobInput }
    'deleteContactAssignment'      { Invoke-DeleteContactAssignment -Params $params -JobInput $jobInput }
    # Tags
    'listTags'                     { Invoke-ListTags -Params $params -Cwd $cwd }
    'getTagById'                   { Invoke-GetTagById -Params $params }
    'getTagByName'                 { Invoke-GetTagByName -Params $params }
    'getTagByDescription'          { Invoke-GetTagByDescription -Params $params }
    'createTag'                    { Invoke-CreateTag -Params $params -JobInput $jobInput }
    'deleteTag'                    { Invoke-DeleteTag -Params $params -JobInput $jobInput }
    # Regions
    'listRegions'                         { Invoke-ListRegions -Params $params -Cwd $cwd }
    'getRegionById'                       { Invoke-GetRegionById -Params $params }
    'getRegionByName'                     { Invoke-GetRegionByName -Params $params }
    'getRegionByDescription'              { Invoke-GetRegionByDescription -Params $params }
    'createRegion'                        { Invoke-CreateRegion -Params $params -JobInput $jobInput }
    'deleteRegion'                        { Invoke-DeleteRegion -Params $params -JobInput $jobInput }
    # Site Groups
    'listSiteGroups'                      { Invoke-ListSiteGroups -Params $params -Cwd $cwd }
    'getSiteGroupById'                    { Invoke-GetSiteGroupById -Params $params }
    'getSiteGroupByName'                  { Invoke-GetSiteGroupByName -Params $params }
    'getSiteGroupByDescription'           { Invoke-GetSiteGroupByDescription -Params $params }
    'createSiteGroup'                     { Invoke-CreateSiteGroup -Params $params -JobInput $jobInput }
    'deleteSiteGroup'                     { Invoke-DeleteSiteGroup -Params $params -JobInput $jobInput }
    # Locations
    'listLocations'                       { Invoke-ListLocations -Params $params -Cwd $cwd }
    'getLocationById'                     { Invoke-GetLocationById -Params $params }
    'getLocationByName'                   { Invoke-GetLocationByName -Params $params }
    'getLocationByDescription'            { Invoke-GetLocationByDescription -Params $params }
    'createLocation'                      { Invoke-CreateLocation -Params $params -JobInput $jobInput }
    'deleteLocation'                      { Invoke-DeleteLocation -Params $params -JobInput $jobInput }
    # Device Roles
    'listDeviceRoles'                     { Invoke-ListDeviceRoles -Params $params -Cwd $cwd }
    'getDeviceRoleById'                   { Invoke-GetDeviceRoleById -Params $params }
    'getDeviceRoleByName'                 { Invoke-GetDeviceRoleByName -Params $params }
    'getDeviceRoleByDescription'          { Invoke-GetDeviceRoleByDescription -Params $params }
    'createDeviceRole'                    { Invoke-CreateDeviceRole -Params $params -JobInput $jobInput }
    'deleteDeviceRole'                    { Invoke-DeleteDeviceRole -Params $params -JobInput $jobInput }
    # Rack Roles
    'listRackRoles'                       { Invoke-ListRackRoles -Params $params -Cwd $cwd }
    'getRackRoleById'                     { Invoke-GetRackRoleById -Params $params }
    'getRackRoleByName'                   { Invoke-GetRackRoleByName -Params $params }
    'getRackRoleByDescription'            { Invoke-GetRackRoleByDescription -Params $params }
    'createRackRole'                      { Invoke-CreateRackRole -Params $params -JobInput $jobInput }
    'deleteRackRole'                      { Invoke-DeleteRackRole -Params $params -JobInput $jobInput }
    # Cables
    'listCables'                          { Invoke-ListCables -Params $params -Cwd $cwd }
    'getCableById'                        { Invoke-GetCableById -Params $params }
    'createCable'                         { Invoke-CreateCable -Params $params -JobInput $jobInput }
    'deleteCable'                         { Invoke-DeleteCable -Params $params -JobInput $jobInput }
    # Inventory Items
    'listInventoryItems'                  { Invoke-ListInventoryItems -Params $params -Cwd $cwd }
    'getInventoryItemById'                { Invoke-GetInventoryItemById -Params $params }
    'getInventoryItemByName'              { Invoke-GetInventoryItemByName -Params $params }
    'getInventoryItemByDescription'       { Invoke-GetInventoryItemByDescription -Params $params }
    'createInventoryItem'                 { Invoke-CreateInventoryItem -Params $params -JobInput $jobInput }
    'deleteInventoryItem'                 { Invoke-DeleteInventoryItem -Params $params -JobInput $jobInput }
    # Console Ports
    'listConsolePorts'                    { Invoke-ListConsolePorts -Params $params -Cwd $cwd }
    'getConsolePortById'                  { Invoke-GetConsolePortById -Params $params }
    'getConsolePortByName'                { Invoke-GetConsolePortByName -Params $params }
    'createConsolePort'                   { Invoke-CreateConsolePort -Params $params -JobInput $jobInput }
    'deleteConsolePort'                   { Invoke-DeleteConsolePort -Params $params -JobInput $jobInput }
    # Console Server Ports
    'listConsoleServerPorts'              { Invoke-ListConsoleServerPorts -Params $params -Cwd $cwd }
    'getConsoleServerPortById'            { Invoke-GetConsoleServerPortById -Params $params }
    'getConsoleServerPortByName'          { Invoke-GetConsoleServerPortByName -Params $params }
    'createConsoleServerPort'             { Invoke-CreateConsoleServerPort -Params $params -JobInput $jobInput }
    'deleteConsoleServerPort'             { Invoke-DeleteConsoleServerPort -Params $params -JobInput $jobInput }
    # Power Ports
    'listPowerPorts'                      { Invoke-ListPowerPorts -Params $params -Cwd $cwd }
    'getPowerPortById'                    { Invoke-GetPowerPortById -Params $params }
    'getPowerPortByName'                  { Invoke-GetPowerPortByName -Params $params }
    'createPowerPort'                     { Invoke-CreatePowerPort -Params $params -JobInput $jobInput }
    'deletePowerPort'                     { Invoke-DeletePowerPort -Params $params -JobInput $jobInput }
    # Power Outlets
    'listPowerOutlets'                    { Invoke-ListPowerOutlets -Params $params -Cwd $cwd }
    'getPowerOutletById'                  { Invoke-GetPowerOutletById -Params $params }
    'getPowerOutletByName'                { Invoke-GetPowerOutletByName -Params $params }
    'createPowerOutlet'                   { Invoke-CreatePowerOutlet -Params $params -JobInput $jobInput }
    'deletePowerOutlet'                   { Invoke-DeletePowerOutlet -Params $params -JobInput $jobInput }
    # Power Panels
    'listPowerPanels'                     { Invoke-ListPowerPanels -Params $params -Cwd $cwd }
    'getPowerPanelById'                   { Invoke-GetPowerPanelById -Params $params }
    'getPowerPanelByName'                 { Invoke-GetPowerPanelByName -Params $params }
    'getPowerPanelByDescription'          { Invoke-GetPowerPanelByDescription -Params $params }
    'createPowerPanel'                    { Invoke-CreatePowerPanel -Params $params -JobInput $jobInput }
    'deletePowerPanel'                    { Invoke-DeletePowerPanel -Params $params -JobInput $jobInput }
    # Power Feeds
    'listPowerFeeds'                      { Invoke-ListPowerFeeds -Params $params -Cwd $cwd }
    'getPowerFeedById'                    { Invoke-GetPowerFeedById -Params $params }
    'getPowerFeedByName'                  { Invoke-GetPowerFeedByName -Params $params }
    'createPowerFeed'                     { Invoke-CreatePowerFeed -Params $params -JobInput $jobInput }
    'deletePowerFeed'                     { Invoke-DeletePowerFeed -Params $params -JobInput $jobInput }
    # Front Ports
    'listFrontPorts'                      { Invoke-ListFrontPorts -Params $params -Cwd $cwd }
    'getFrontPortById'                    { Invoke-GetFrontPortById -Params $params }
    'getFrontPortByName'                  { Invoke-GetFrontPortByName -Params $params }
    'createFrontPort'                     { Invoke-CreateFrontPort -Params $params -JobInput $jobInput }
    'deleteFrontPort'                     { Invoke-DeleteFrontPort -Params $params -JobInput $jobInput }
    # Rear Ports
    'listRearPorts'                       { Invoke-ListRearPorts -Params $params -Cwd $cwd }
    'getRearPortById'                     { Invoke-GetRearPortById -Params $params }
    'getRearPortByName'                   { Invoke-GetRearPortByName -Params $params }
    'createRearPort'                      { Invoke-CreateRearPort -Params $params -JobInput $jobInput }
    'deleteRearPort'                      { Invoke-DeleteRearPort -Params $params -JobInput $jobInput }
    # Device Bays
    'listDeviceBays'                      { Invoke-ListDeviceBays -Params $params -Cwd $cwd }
    'getDeviceBayById'                    { Invoke-GetDeviceBayById -Params $params }
    'getDeviceBayByName'                  { Invoke-GetDeviceBayByName -Params $params }
    'createDeviceBay'                     { Invoke-CreateDeviceBay -Params $params -JobInput $jobInput }
    'deleteDeviceBay'                     { Invoke-DeleteDeviceBay -Params $params -JobInput $jobInput }
    # Module Types
    'listModuleTypes'                     { Invoke-ListModuleTypes -Params $params -Cwd $cwd }
    'getModuleTypeById'                   { Invoke-GetModuleTypeById -Params $params }
    'getModuleTypeByModel'                { Invoke-GetModuleTypeByModel -Params $params }
    'getModuleTypeByDescription'          { Invoke-GetModuleTypeByDescription -Params $params }
    'createModuleType'                    { Invoke-CreateModuleType -Params $params -JobInput $jobInput }
    'deleteModuleType'                    { Invoke-DeleteModuleType -Params $params -JobInput $jobInput }
    # Modules
    'listModules'                         { Invoke-ListModules -Params $params -Cwd $cwd }
    'getModuleById'                       { Invoke-GetModuleById -Params $params }
    'createModule'                        { Invoke-CreateModule -Params $params -JobInput $jobInput }
    'deleteModule'                        { Invoke-DeleteModule -Params $params -JobInput $jobInput }
    # Module Bays
    'listModuleBays'                      { Invoke-ListModuleBays -Params $params -Cwd $cwd }
    'getModuleBayById'                    { Invoke-GetModuleBayById -Params $params }
    'getModuleBayByName'                  { Invoke-GetModuleBayByName -Params $params }
    'createModuleBay'                     { Invoke-CreateModuleBay -Params $params -JobInput $jobInput }
    'deleteModuleBay'                     { Invoke-DeleteModuleBay -Params $params -JobInput $jobInput }
    default                        { throw "Unknown tool: $tool" }
  }
  
  Write-XYProgress 1.0 'Complete'
  Write-XYSuccess -Data $result -Description "DCIM operation completed successfully"
}
catch {
  $errorMsg = $_.Exception.Message
  if ($_.ErrorDetails -and $_.ErrorDetails.Message) {
    try {
      $errorDetails = $_.ErrorDetails.Message | ConvertFrom-Json
      if ($errorDetails.detail) { $errorMsg = $errorDetails.detail }
    } catch {}
  }
  Write-XYError -Code 1 -Description "Error: $errorMsg"
  exit 1
}
#endregion
