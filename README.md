<p align="center"><img src="https://raw.githubusercontent.com/talder/xyOps-Netbox-DCIM/refs/heads/main/logo.png" height="108" alt="Logo"/></p>
<h1 align="center">xyOps NetBox DCIM</h1>

# xyOps NetBox DCIM Plugin

[![Version](https://img.shields.io/badge/version-1.3.0-blue.svg)](https://github.com/talder/xyOps-Netbox-DCIM/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![PowerShell](https://img.shields.io/badge/PowerShell-7.0+-blue.svg)](https://github.com/PowerShell/PowerShell)
[![NetBox](https://img.shields.io/badge/NetBox-4.5-0098ff.svg)](https://docs.netbox.dev/)
[![Platform](https://img.shields.io/badge/Platform-Linux%20%7C%20Windows%20%7C%20macOS-lightgrey.svg)]()

A comprehensive xyOps Event Plugin for NetBox 4.5 DCIM (Data Center Infrastructure Management) containing **171 tools** across **31 categories** for managing Sites, Devices, Racks, Interfaces, Manufacturers, Device Types, Platforms, Contacts, Contact Roles, Contact Groups, Contact Assignments, Tags, Regions, Site Groups, Locations, Device Roles, Rack Roles, Cables, Inventory Items, Console Ports, Console Server Ports, Power Ports, Power Outlets, Power Panels, Power Feeds, Front Ports, Rear Ports, Device Bays, Module Types, Modules, and Module Bays using the [PowerNetbox](https://github.com/ctrl-alt-automate/PowerNetbox) module.

## Disclaimer

**USE AT YOUR OWN RISK.** This software is provided "as is", without warranty of any kind, express or implied. The author and contributors are not responsible for any damages, data loss, or other issues that may arise from the use of this software. Always test in non-production environments first.

---

## Table of Contents

- [Quick Start](#quick-start)
- [Installation](#installation)
- [Tools Overview](#tools-overview)
- [Site Tools](#site-tools)
- [Device Tools](#device-tools)
- [Rack Tools](#rack-tools)
- [Interface Tools](#interface-tools)
- [Manufacturer Tools](#manufacturer-tools)
- [Device Type Tools](#device-type-tools)
- [Platform Tools](#platform-tools)
- [Contact Tools](#contact-tools)
- [Contact Role Tools](#contact-role-tools)
- [Contact Group Tools](#contact-group-tools)
- [Contact Assignment Tools](#contact-assignment-tools)
- [Tag Tools](#tag-tools)
- [Region Tools](#region-tools)
- [Site Group Tools](#site-group-tools)
- [Location Tools](#location-tools)
- [Device Role Tools](#device-role-tools)
- [Rack Role Tools](#rack-role-tools)
- [Cable Tools](#cable-tools)
- [Inventory Item Tools](#inventory-item-tools)
- [Console Port Tools](#console-port-tools)
- [Console Server Port Tools](#console-server-port-tools)
- [Power Port Tools](#power-port-tools)
- [Power Outlet Tools](#power-outlet-tools)
- [Power Panel Tools](#power-panel-tools)
- [Power Feed Tools](#power-feed-tools)
- [Front Port Tools](#front-port-tools)
- [Rear Port Tools](#rear-port-tools)
- [Device Bay Tools](#device-bay-tools)
- [Module Type Tools](#module-type-tools)
- [Module Tools](#module-tools)
- [Module Bay Tools](#module-bay-tools)
- [Smart Object Resolution](#smart-object-resolution)
- [Input from Previous Job](#input-from-previous-job)
- [Data Export](#data-export)
- [Output Data Reference](#output-data-reference)
- [Dependencies](#dependencies)
- [License](#license)
- [Version History](#version-history)

---

## Quick Start

1. Install the plugin in xyOps (copy to plugins directory or install from Marketplace)
2. Configure secrets `NETBOX_URL` and `NETBOX_API_TOKEN` in the Secret Vault
3. Add the DCIM event to any job
4. Select a tool from the dropdown menu
5. Run the job

---

## Installation

### From xyOps Marketplace

1. Navigate to xyOps Marketplace
2. Search for "NetBox DCIM"
3. Click Install

### Manual Installation

```bash
cd /opt/xyops/plugins
git clone https://github.com/talder/xyOps-Netbox-DCIM.git
```

### PowerNetbox Module

The plugin will **automatically install** the PowerNetbox module on first run.

If auto-installation fails, install it manually:

```powershell
Install-Module -Name PowerNetbox -Scope CurrentUser
```

### Secrets Configuration

Configure the following secrets in the xyOps Secret Vault:

| Secret Name | Description |
|-------------|-------------|
| `NETBOX_URL` | Base URL of your NetBox instance (e.g., `https://netbox.example.com`) |
| `NETBOX_API_TOKEN` | Your NetBox API authentication token |

**Obtaining a NetBox API Token:**

1. Log in to your NetBox instance
2. Navigate to your user profile (top right menu)
3. Click on "API Tokens"
4. Click "Add a token"
5. Set appropriate permissions (DCIM read/write)
6. Copy the generated token to the xyOps Secret Vault

---

## Tools Overview

| Category | Tool | Description |
|----------|------|-------------|
| **Sites** | List | List all sites with optional filters |
| | Get by NetBox ID | Look up a site by its NetBox ID |
| | Get by Name | Find by name (partial match) |
| | Get by Description | Search by partial description match |
| | Create | Create a new site |
| | Delete | Delete a site by NetBox ID |
| **Devices** | List | List all devices with optional filters |
| | Get by NetBox ID | Look up a device by its NetBox ID |
| | Get by Name | Find by name (partial match) |
| | Get by Description | Search by partial description match |
| | Create | Create a new device with type, role, and site |
| | Delete | Delete a device by NetBox ID |
| **Racks** | List | List all racks with optional filters |
| | Get by NetBox ID | Look up a rack by its NetBox ID |
| | Get by Name | Find by name (partial match) |
| | Get by Description | Search by partial description match |
| | Create | Create a new rack with site and dimensions |
| | Delete | Delete a rack by NetBox ID |
| **Interfaces** | List | List all interfaces with optional filters |
| | Get by NetBox ID | Look up an interface by its NetBox ID |
| | Get by Name | Find by name on a specific device |
| | Get by Description | Search by partial description match |
| | Create | Create a new interface on a device |
| | Delete | Delete an interface by NetBox ID |
| **Manufacturers** | List | List all manufacturers with optional filters |
| | Get by NetBox ID | Look up a manufacturer by its NetBox ID |
| | Get by Name | Find by name (partial match) |
| | Get by Description | Search by partial description match |
| | Create | Create a new manufacturer |
| | Delete | Delete a manufacturer by NetBox ID |
| **Device Types** | List | List all device types with optional filters |
| | Get by NetBox ID | Look up a device type by its NetBox ID |
| | Get by Model | Find by model name (partial match) |
| | Get by Description | Search by partial description match |
| | Create | Create a new device type with manufacturer |
| | Delete | Delete a device type by NetBox ID |
| **Platforms** | List | List all platforms with optional filters |
| | Get by NetBox ID | Look up a platform by its NetBox ID |
| | Get by Name | Find by name (partial match) |
| | Get by Description | Search by partial description match |
| | Create | Create a new platform |
| | Delete | Delete a platform by NetBox ID |
| **Contacts** | List | List all contacts with optional filters |
| | Get by NetBox ID | Look up a contact by its NetBox ID |
| | Get by Name | Find by name (partial match) |
| | Get by Description | Search by partial description match |
| | Create | Create a new contact |
| | Delete | Delete a contact by NetBox ID |
| **Contact Roles** | List | List all contact roles with optional filters |
| | Get by NetBox ID | Look up a contact role by its NetBox ID |
| | Get by Name | Find by name (partial match) |
| | Get by Description | Search by partial description match |
| | Create | Create a new contact role |
| | Delete | Delete a contact role by NetBox ID |
| **Contact Groups** | List | List all contact groups with optional filters |
| | Get by NetBox ID | Look up a contact group by its NetBox ID |
| | Get by Name | Find by name (partial match) |
| | Get by Description | Search by partial description match |
| | Create | Create a new contact group |
| | Delete | Delete a contact group by NetBox ID |
| **Contact Assignments** | List | List all contact assignments with optional filters |
| | Get by NetBox ID | Look up an assignment by its NetBox ID |
| | Create | Create a new contact assignment |
| | Delete | Delete a contact assignment by NetBox ID |
| **Tags** | List | List all tags with optional filters |
| | Get by NetBox ID | Look up a tag by its NetBox ID |
| | Get by Name | Find by name (partial match) |
| | Get by Description | Search by partial description match |
| | Create | Create a new tag |
| | Delete | Delete a tag by NetBox ID |
| **Regions** | List, Get by ID/Name/Description, Create, Delete | Hierarchical geographic regions (6 tools) |
| **Site Groups** | List, Get by ID/Name/Description, Create, Delete | Logical site groupings (6 tools) |
| **Locations** | List, Get by ID/Name/Description, Create, Delete | Physical locations within sites (6 tools) |
| **Device Roles** | List, Get by ID/Name/Description, Create, Delete | Device functional roles with color (6 tools) |
| **Rack Roles** | List, Get by ID/Name/Description, Create, Delete | Rack functional roles with color (6 tools) |
| **Cables** | List, Get by ID, Create, Delete | Cable connections between interfaces (4 tools) |
| **Inventory Items** | List, Get by ID/Name/Description, Create, Delete | Hardware inventory tracking (6 tools) |
| **Console Ports** | List, Get by ID/Name, Create, Delete | Console port management (5 tools) |
| **Console Server Ports** | List, Get by ID/Name, Create, Delete | Console server port management (5 tools) |
| **Power Ports** | List, Get by ID/Name, Create, Delete | Device power port management (5 tools) |
| **Power Outlets** | List, Get by ID/Name, Create, Delete | Device power outlet management (5 tools) |
| **Power Panels** | List, Get by ID/Name/Description, Create, Delete | Facility power panel management (6 tools) |
| **Power Feeds** | List, Get by ID/Name, Create, Delete | Power feed management (5 tools) |
| **Front Ports** | List, Get by ID/Name, Create, Delete | Patch panel front port management (5 tools) |
| **Rear Ports** | List, Get by ID/Name, Create, Delete | Patch panel rear port management (5 tools) |
| **Device Bays** | List, Get by ID/Name, Create, Delete | Device bay (chassis slot) management (5 tools) |
| **Module Types** | List, Get by ID/Model/Description, Create, Delete | Module hardware types (6 tools) |
| **Modules** | List, Get by ID, Create, Delete | Installed module management (4 tools) |
| **Module Bays** | List, Get by ID/Name, Create, Delete | Module bay (slot) management (5 tools) |

---

## Site Tools

### List Sites

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Name | Text | - | Filter by site name |
| Status | Select | All | Active, Planned, Staging, Decommissioning, Retired |

### Get Site by NetBox ID

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the site |

### Get Site by Name

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Site Name | Text | - | Partial name to search |

### Get Site by Description

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Site

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Name | Text | - | Name for the new site |
| Slug | Text | - | URL-friendly slug (auto-generated if empty) |
| Status | Select | Active | Active, Planned, Staging, Decommissioning, Retired |
| Description | Text | - | Description for the site |

### Delete Site

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the site to delete |

---

## Device Tools

### List Devices

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Name | Text | - | Filter by device name |
| Site | Text | - | Filter by site name or slug |
| Role | Text | - | Filter by device role |
| Status | Select | All | Active, Planned, Staged, Failed, Offline, Decommissioning, Inventory |

### Get Device by NetBox ID

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the device |

### Get Device by Name

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Device Name | Text | - | Partial name to search |

### Get Device by Description

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Device

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Name | Text | - | Name for the new device |
| Device Type | Text | - | Model name or NetBox ID |
| Role | Text | - | Role name, slug, or NetBox ID |
| Site | Text | - | Site name, slug, or NetBox ID |
| Status | Select | Active | Active, Planned, Staged, Failed, Offline, Decommissioning, Inventory |
| Serial Number | Text | - | Serial number (optional) |

### Delete Device

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the device to delete |

---

## Rack Tools

### List Racks

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Name | Text | - | Filter by rack name |
| Site | Text | - | Filter by site name or slug |

### Get Rack by NetBox ID

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the rack |

### Get Rack by Name

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Rack Name | Text | - | Partial name to search |

### Get Rack by Description

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Rack

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Name | Text | - | Name for the new rack |
| Site | Text | - | Site name, slug, or NetBox ID |
| Status | Select | Active | Active, Planned, Reserved, Available, Deprecated |
| Height (U) | Number | 42 | Rack height in rack units |
| Width | Select | 19 inch | 19 inch, 21 inch, 23 inch |
| Description | Text | - | Description for the rack |

### Delete Rack

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the rack to delete |

---

## Interface Tools

### List Interfaces

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Device | Text | - | Filter by device name or NetBox ID |
| Name | Text | - | Filter by interface name |
| Type | Text | - | Filter by interface type (e.g., `1000base-t`) |

### Get Interface by NetBox ID

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the interface |

### Get Interface by Name

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Device | Text | - | Device name or NetBox ID (required) |
| Interface Name | Text | - | Name of the interface (e.g., `GigabitEthernet0/1`) |

### Get Interface by Description

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Interface

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Device | Text | - | Device name or NetBox ID |
| Name | Text | - | Name for the interface (e.g., `GigabitEthernet0/1`) |
| Type | Select | Virtual | Virtual, 1000BASE-T, 10GBASE-T, 25GBASE-X, 40GBASE-X, 100GBASE-X, LAG, Other |
| Description | Text | - | Description for the interface |

### Delete Interface

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the interface to delete |

---

## Manufacturer Tools

### List Manufacturers
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Name | Text | - | Filter by manufacturer name |

### Get Manufacturer by NetBox ID
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the manufacturer |

### Get Manufacturer by Name
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Manufacturer Name | Text | - | Partial name to search |

### Get Manufacturer by Description
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Manufacturer
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Name | Text | - | Name for the new manufacturer |
| Slug | Text | - | URL-friendly slug (auto-generated if empty) |
| Description | Text | - | Description for the manufacturer |

### Delete Manufacturer
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the manufacturer to delete |

---

## Device Type Tools

### List Device Types
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Model | Text | - | Filter by model name |
| Manufacturer | Text | - | Filter by manufacturer |

### Get Device Type by NetBox ID
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the device type |

### Get Device Type by Model
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Model | Text | - | Partial model name to search |

### Get Device Type by Description
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Device Type
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Model | Text | - | Model name for the new device type |
| Manufacturer | Text | - | Manufacturer name or NetBox ID |
| Slug | Text | - | URL-friendly slug (auto-generated if empty) |
| Part Number | Text | - | Part number (optional) |
| Height (U) | Number | - | Rack height in units (optional) |
| Description | Text | - | Description for the device type |

### Delete Device Type
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the device type to delete |

---

## Platform Tools

### List Platforms
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Name | Text | - | Filter by platform name |
| Manufacturer | Text | - | Filter by manufacturer |

### Get Platform by NetBox ID
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the platform |

### Get Platform by Name
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Platform Name | Text | - | Partial name to search |

### Get Platform by Description
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Platform
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Name | Text | - | Name for the new platform |
| Slug | Text | - | URL-friendly slug (auto-generated if empty) |
| Manufacturer | Text | - | Manufacturer name or NetBox ID (optional) |
| Description | Text | - | Description for the platform |

### Delete Platform
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the platform to delete |

---

## Contact Tools

### List Contacts
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Name | Text | - | Filter by contact name |
| Group | Text | - | Filter by contact group |

### Get Contact by NetBox ID
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the contact |

### Get Contact by Name
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Contact Name | Text | - | Partial name to search |

### Get Contact by Description
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Contact
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Name | Text | - | Name for the new contact |
| Title | Text | - | Job title (optional) |
| Phone | Text | - | Phone number (optional) |
| Email | Text | - | Email address (optional) |
| Group | Text | - | Contact group name or NetBox ID (optional) |
| Description | Text | - | Description for the contact |

### Delete Contact
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the contact to delete |

---

## Contact Role Tools

### List Contact Roles
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Name | Text | - | Filter by role name |

### Get Contact Role by NetBox ID
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the contact role |

### Get Contact Role by Name
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Role Name | Text | - | Partial name to search |

### Get Contact Role by Description
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Contact Role
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Name | Text | - | Name for the new contact role |
| Slug | Text | - | URL-friendly slug (auto-generated if empty) |
| Description | Text | - | Description for the contact role |

### Delete Contact Role
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the contact role to delete |

---

## Contact Group Tools

### List Contact Groups
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Name | Text | - | Filter by group name |

### Get Contact Group by NetBox ID
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the contact group |

### Get Contact Group by Name
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Group Name | Text | - | Partial name to search |

### Get Contact Group by Description
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Contact Group
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Name | Text | - | Name for the new contact group |
| Slug | Text | - | URL-friendly slug (auto-generated if empty) |
| Parent Group | Text | - | Parent group name or NetBox ID (optional) |
| Description | Text | - | Description for the contact group |

### Delete Contact Group
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the contact group to delete |

---

## Contact Assignment Tools

### List Contact Assignments
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Contact | Text | - | Filter by contact name or NetBox ID |
| Content Type | Select | All | All, dcim.site, dcim.device, dcim.rack, dcim.manufacturer |

### Get Contact Assignment by NetBox ID
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the contact assignment |

### Create Contact Assignment
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Content Type | Select | dcim.site | dcim.site, dcim.device, dcim.rack, dcim.manufacturer |
| Object ID | Number | - | NetBox ID of the object to assign |
| Contact | Text | - | Contact name or NetBox ID |
| Role | Text | - | Contact role name, slug, or NetBox ID |
| Priority | Select | - | Primary, Secondary, Tertiary, Inactive |

### Delete Contact Assignment
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the contact assignment to delete |

---

## Tag Tools

### List Tags
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Name | Text | - | Filter by tag name |

### Get Tag by NetBox ID
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| NetBox ID | Number | - | The NetBox ID of the tag |

### Get Tag by Name
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Tag Name | Text | - | Partial name to search |

### Get Tag by Description
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Description | Text | - | Partial description text to search |

### Create Tag
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to value in previous job data |
| Name | Text | - | Name for the new tag |
| Slug | Text | - | URL-friendly slug (auto-generated if empty) |
|| Color | Color Picker | #9e9e9e | Pick a color or enter hex code |
| Description | Text | - | Description for the tag |

### Delete Tag
| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| Input Source | Select | Manual Input | Manual Input or From Previous Job |
| Data Path | Text | - | Dot-path to ID in previous job data |
| NetBox ID | Number | - | The NetBox ID of the tag to delete |

---

## Region Tools

Manage hierarchical geographic regions. Each region can have a parent region for nested hierarchies. Tools: List, Get by ID, Get by Name, Get by Description, Create, Delete.

---

## Site Group Tools

Manage logical site groupings. Site groups support hierarchical nesting with parent groups. Tools: List, Get by ID, Get by Name, Get by Description, Create, Delete.

---

## Location Tools

Manage physical locations within sites (buildings, floors, rooms, cages). Locations require a site and support hierarchical nesting. Tools: List (filter by name/site), Get by ID, Get by Name, Get by Description, Create, Delete.

---

## Device Role Tools

Manage device functional roles (e.g., Access Switch, Router, Firewall). Device roles include a color field with a color picker on create, displayed as color name with hex code. Tools: List, Get by ID, Get by Name, Get by Description, Create, Delete.

---

## Rack Role Tools

Manage rack functional roles (e.g., Compute, Storage, Network). Rack roles include a color field. Tools: List, Get by ID, Get by Name, Get by Description, Create, Delete.

---

## Cable Tools

Manage physical cable connections between device interfaces. Cable creation takes Device A + Interface A and Device B + Interface B, resolving them to the NetBox termination format automatically. Supports cable types (CAT5e, CAT6, fiber, etc.), colors, and length. Tools: List (filter by site/device), Get by ID, Create, Delete.

---

## Inventory Item Tools

Track hardware inventory items installed in devices (SFPs, memory, PSUs, etc.). Tools: List (filter by device/name), Get by ID, Get by Name, Get by Description, Create, Delete.

---

## Console Port Tools

Manage console ports on devices. Supports port types (DE-9, RJ-45, USB, etc.) and baud rate speeds. Tools: List (filter by device), Get by ID, Get by Name, Create, Delete.

---

## Console Server Port Tools

Manage console server ports. Same port types and speeds as console ports. Tools: List (filter by device), Get by ID, Get by Name, Create, Delete.

---

## Power Port Tools

Manage device power ports (input). Supports port types (IEC, NEMA, etc.) and maximum/allocated draw in watts. Tools: List (filter by device), Get by ID, Get by Name, Create, Delete.

---

## Power Outlet Tools

Manage device power outlets (output). Supports outlet types. Tools: List (filter by device), Get by ID, Get by Name, Create, Delete.

---

## Power Panel Tools

Manage facility power panels. Power panels are associated with a site and optional location. Tools: List (filter by name/site), Get by ID, Get by Name, Get by Description, Create, Delete.

---

## Power Feed Tools

Manage power feeds from panels to racks. Supports status, type (primary/redundant), voltage, and amperage. Tools: List, Get by ID, Get by Name, Create, Delete.

---

## Front Port Tools

Manage patch panel front ports. Each front port maps to a rear port and position. Supports various connector types (8P8C, LC, SC, etc.). Tools: List (filter by device), Get by ID, Get by Name, Create, Delete.

---

## Rear Port Tools

Manage patch panel rear ports. Each rear port can have multiple positions for mapping to front ports. Tools: List (filter by device), Get by ID, Get by Name, Create, Delete.

---

## Device Bay Tools

Manage device bays (chassis slots for sub-devices). Tools: List (filter by device), Get by ID, Get by Name, Create, Delete.

---

## Module Type Tools

Manage module hardware types (line cards, expansion modules, etc.). Search by model name. Tools: List (filter by manufacturer), Get by ID, Get by Model, Get by Description, Create, Delete.

---

## Module Tools

Manage installed modules in device bays. Tools: List (filter by device), Get by ID, Create, Delete.

---

## Module Bay Tools

Manage module bays (slots that accept modules). Tools: List (filter by device), Get by ID, Get by Name, Create, Delete.

---

## Smart Object Resolution

When creating resources, you can reference related objects by **name** or **NetBox ID**. The plugin automatically resolves names to IDs.

| Object | Accepted Values | Examples |
|--------|----------------|----------|
| Site | Name, Slug, or ID | `Amsterdam DC`, `amsterdam-dc`, `42` |
| Device Type | Model name or ID | `Catalyst 9300`, `15` |
| Device Role | Name, Slug, or ID | `Access Switch`, `access-switch`, `3` |
| Device | Name or ID | `sw-core-01`, `88` |
| Rack | Name or ID | `Rack A1`, `12` |
| Manufacturer | Name, Slug, or ID | `Cisco`, `cisco`, `5` |
| Contact | Name or ID | `John Doe`, `7` |
| Contact Role | Name, Slug, or ID | `Admin`, `admin`, `2` |
| Contact Group | Name or ID | `Engineering`, `3` |
| Generic (Regions, Locations, etc.) | Name, Slug, or ID | `Europe`, `server-room-1`, `8` |

**Resolution Logic:**

1. **Pure numbers** (e.g., `42`) are treated as NetBox IDs
2. **Text values** trigger a search by name or slug
3. **Single match** → resolved automatically
4. **No matches** → error with helpful message
5. **Multiple matches** → error listing all matches

---

## Input from Previous Job

All **create** and **delete** tools support receiving data from a linked previous job:

1. Set **Input Source** to "From Previous Job"
2. Specify a **Data Path** (dot-separated) to navigate the previous job's output (e.g., `result.id`, `result.name`)

This allows chaining multiple xyOps plugins together in automated workflows.

### Example: Create Site then Create Rack

**Step 1 — Create Site outputs:**

```json
{
  "tool": "createSite",
  "data": {
    "id": 5,
    "name": "Amsterdam DC",
    "slug": "amsterdam-dc",
    "status": { "label": "Active" }
  }
}
```

**Step 2 — Create Rack reads the site from that output:**

```
Tool:          Racks - Create
Input Source:  From Previous Job [input]
Data Path:     data.name
Name:          Rack A1
Site:          (resolved from previous job)
Height (U):    42
```

### Example: Create Device with Smart Resolution

```
Tool:          Devices - Create
Input Source:  Manual Input [field]
Name:          sw-core-01
Device Type:   Catalyst 9300
Role:          Access Switch
Site:          Amsterdam DC
Status:        Active
Serial:        FOC1234X5YZ
```

The plugin resolves "Catalyst 9300", "Access Switch", and "Amsterdam DC" to their respective NetBox IDs.

### Example: Delete from Previous Job

```
Tool:          Devices - Delete
Input Source:  From Previous Job [input]
Data Path:     data.id
NetBox ID:     (ignored when source is 'input')
```

### Data Path Reference

| Previous Job Output | Data Path | Resolved Value |
|--------------------|-----------|---------|
| `{ "data": { "id": 42 } }` | `data.id` | `42` |
| `{ "data": { "name": "sw-core-01" } }` | `data.name` | `sw-core-01` |
| `{ "data": { "site": { "name": "DC1" } } }` | `data.site.name` | `DC1` |
| `{ "result": { "device": { "id": 88 } } }` | `result.device.id` | `88` |

---

## Data Export

All list operations automatically generate downloadable files:
- **CSV** — comma-separated values with headers
- **Markdown** — formatted table with timestamp

---

## Output Data Reference

All tools output structured data accessible to downstream workflow events via `data.*` paths.

| Tool | Key Output Fields |
|------|-------------------|
| List Sites | `data.count`, `data.data` |
| Get Site | `data.data` (site object) |
| Create Site | `data.data` (created site) |
| Delete Site | `data.deleted`, `data.data` (deleted site) |
| List Devices | `data.count`, `data.data` |
| Get Device | `data.data` (device object) |
| Create Device | `data.data` (created device) |
| Delete Device | `data.deleted`, `data.data` (deleted device) |
| List Racks | `data.count`, `data.data` |
| Get Rack | `data.data` (rack object) |
| Create Rack | `data.data` (created rack) |
| Delete Rack | `data.deleted`, `data.data` (deleted rack) |
| List Interfaces | `data.count`, `data.data` |
| Get Interface | `data.data` (interface object) |
| Create Interface | `data.data` (created interface) |
| Delete Interface | `data.deleted`, `data.data` (deleted interface) |
| List Manufacturers | `data.count`, `data.data` |
| Get Manufacturer | `data.data` (manufacturer object) |
| Create Manufacturer | `data.data` (created manufacturer) |
| Delete Manufacturer | `data.deleted`, `data.data` (deleted manufacturer) |
| List Device Types | `data.count`, `data.data` |
| Get Device Type | `data.data` (device type object) |
| Create Device Type | `data.data` (created device type) |
| Delete Device Type | `data.deleted`, `data.data` (deleted device type) |
| List Platforms | `data.count`, `data.data` |
| Get Platform | `data.data` (platform object) |
| Create Platform | `data.data` (created platform) |
| Delete Platform | `data.deleted`, `data.data` (deleted platform) |
| List Contacts | `data.count`, `data.data` |
| Get Contact | `data.data` (contact object) |
| Create Contact | `data.data` (created contact) |
| Delete Contact | `data.deleted`, `data.data` (deleted contact) |
| List Contact Roles | `data.count`, `data.data` |
| Get Contact Role | `data.data` (contact role object) |
| Create Contact Role | `data.data` (created contact role) |
| Delete Contact Role | `data.deleted`, `data.data` (deleted contact role) |
| List Contact Groups | `data.count`, `data.data` |
| Get Contact Group | `data.data` (contact group object) |
| Create Contact Group | `data.data` (created contact group) |
| Delete Contact Group | `data.deleted`, `data.data` (deleted contact group) |
| List Contact Assignments | `data.count`, `data.data` |
| Get Contact Assignment | `data.data` (assignment object) |
| Create Contact Assignment | `data.data` (created assignment) |
| Delete Contact Assignment | `data.deleted`, `data.data` (deleted assignment) |
| List Tags | `data.count`, `data.data` |
| Get Tag | `data.data` (tag object) |
| Create Tag | `data.data` (created tag) |
| Delete Tag | `data.deleted`, `data.data` (deleted tag) |
| List Regions | `data.count`, `data.data` |
| Get Region | `data.data` (region object) |
| Create Region | `data.data` (created region) |
| Delete Region | `data.deleted`, `data.data` (deleted region) |
| List Site Groups | `data.count`, `data.data` |
| Get Site Group | `data.data` (site group object) |
| Create Site Group | `data.data` (created site group) |
| Delete Site Group | `data.deleted`, `data.data` (deleted site group) |
| List Locations | `data.count`, `data.data` |
| Get Location | `data.data` (location object) |
| Create Location | `data.data` (created location) |
| Delete Location | `data.deleted`, `data.data` (deleted location) |
| List Device Roles | `data.count`, `data.data` |
| Get Device Role | `data.data` (device role object) |
| Create Device Role | `data.data` (created device role) |
| Delete Device Role | `data.deleted`, `data.data` (deleted device role) |
| List Rack Roles | `data.count`, `data.data` |
| Get Rack Role | `data.data` (rack role object) |
| Create Rack Role | `data.data` (created rack role) |
| Delete Rack Role | `data.deleted`, `data.data` (deleted rack role) |
| List Cables | `data.count`, `data.data` |
| Get Cable | `data.data` (cable object) |
| Create Cable | `data.data` (created cable) |
| Delete Cable | `data.deleted`, `data.data` (deleted cable) |
| List Inventory Items | `data.count`, `data.data` |
| Get Inventory Item | `data.data` (inventory item object) |
| Create Inventory Item | `data.data` (created inventory item) |
| Delete Inventory Item | `data.deleted`, `data.data` (deleted inventory item) |
| List Console Ports | `data.count`, `data.data` |
| Get Console Port | `data.data` (console port object) |
| Create Console Port | `data.data` (created console port) |
| Delete Console Port | `data.deleted`, `data.data` (deleted console port) |
| List Console Server Ports | `data.count`, `data.data` |
| Get Console Server Port | `data.data` (console server port object) |
| Create Console Server Port | `data.data` (created console server port) |
| Delete Console Server Port | `data.deleted`, `data.data` (deleted console server port) |
| List Power Ports | `data.count`, `data.data` |
| Get Power Port | `data.data` (power port object) |
| Create Power Port | `data.data` (created power port) |
| Delete Power Port | `data.deleted`, `data.data` (deleted power port) |
| List Power Outlets | `data.count`, `data.data` |
| Get Power Outlet | `data.data` (power outlet object) |
| Create Power Outlet | `data.data` (created power outlet) |
| Delete Power Outlet | `data.deleted`, `data.data` (deleted power outlet) |
| List Power Panels | `data.count`, `data.data` |
| Get Power Panel | `data.data` (power panel object) |
| Create Power Panel | `data.data` (created power panel) |
| Delete Power Panel | `data.deleted`, `data.data` (deleted power panel) |
| List Power Feeds | `data.count`, `data.data` |
| Get Power Feed | `data.data` (power feed object) |
| Create Power Feed | `data.data` (created power feed) |
| Delete Power Feed | `data.deleted`, `data.data` (deleted power feed) |
| List Front Ports | `data.count`, `data.data` |
| Get Front Port | `data.data` (front port object) |
| Create Front Port | `data.data` (created front port) |
| Delete Front Port | `data.deleted`, `data.data` (deleted front port) |
| List Rear Ports | `data.count`, `data.data` |
| Get Rear Port | `data.data` (rear port object) |
| Create Rear Port | `data.data` (created rear port) |
| Delete Rear Port | `data.deleted`, `data.data` (deleted rear port) |
| List Device Bays | `data.count`, `data.data` |
| Get Device Bay | `data.data` (device bay object) |
| Create Device Bay | `data.data` (created device bay) |
| Delete Device Bay | `data.deleted`, `data.data` (deleted device bay) |
| List Module Types | `data.count`, `data.data` |
| Get Module Type | `data.data` (module type object) |
| Create Module Type | `data.data` (created module type) |
| Delete Module Type | `data.deleted`, `data.data` (deleted module type) |
| List Modules | `data.count`, `data.data` |
| Get Module | `data.data` (module object) |
| Create Module | `data.data` (created module) |
| Delete Module | `data.deleted`, `data.data` (deleted module) |
| List Module Bays | `data.count`, `data.data` |
| Get Module Bay | `data.data` (module bay object) |
| Create Module Bay | `data.data` (created module bay) |
| Delete Module Bay | `data.deleted`, `data.data` (deleted module bay) |

All tools include `data.tool` containing the tool identifier.

---

## Dependencies

- [PowerNetbox](https://github.com/ctrl-alt-automate/PowerNetbox) — auto-installed on first run
- PowerShell 7.0+
- NetBox 4.5 instance with API access

---

## License

This project is licensed under the MIT License. See the [LICENSE.md](LICENSE.md) file for details.

---

## Author

**Tim Alderweireldt**
- Plugin: xyOps NetBox DCIM
- Year: 2026

---

## Version History

### v1.3.0 (2026-02-21)
- Expanded to **171 tools** across **31 categories** (+101 new tools, +19 new categories)
- **New High-Value categories**: Regions (6), Site Groups (6), Locations (6), Device Roles (6), Rack Roles (6), Cables (4), Inventory Items (6)
- **New Medium-Value categories**: Console Ports (5), Console Server Ports (5), Power Ports (5), Power Outlets (5), Power Panels (6), Power Feeds (5), Front Ports (5), Rear Ports (5), Device Bays (5), Module Types (6), Modules (4), Module Bays (5)
- Generic object resolver (`Resolve-NBGeneric`) for flexible name/slug/ID resolution
- Color field support for Device Roles and Rack Roles (same as Tags)
- Cable creation with automatic interface termination resolution
- Alphabetically sorted tool dropdown for easier navigation
- Tag color display upgraded to inline color swatch bars (replacing color-hex.com links)
- Tag HTML tables now use full-width layout with increased cell padding

### v1.2.0 (2026-02-20)
- Expanded to **70 granular tools** across 12 categories
- Added **Manufacturers** (6), **Device Types** (6), **Platforms** (6), **Contacts** (6), **Contact Roles** (6), **Contact Groups** (6), **Contact Assignments** (4), **Tags** (6)
- New resolvers: Manufacturer, Contact, Contact Role, Contact Group
- Tenancy API integration for contact management
- Extras API integration for tag management
- Tag color enhancements: color picker on create, clickable color links in HTML output, color name resolver for NetBox's 27 built-in colors

### v1.0.0 (2026-02-20)
- Initial release — standalone DCIM plugin extracted from xyOps-Netbox
- **24 granular tools** across 4 categories (Sites, Devices, Racks, Interfaces)
- Smart object resolution for Devices (type, role, site by name or ID)
- Input from Previous Job support on all create and delete tools
- CSV and Markdown export for all list operations
- Automatic PowerNetbox module installation on first run

---

**Need help?** Open an issue on GitHub or contact the author.
