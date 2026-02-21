# Changelog

All notable changes to the **xyOps NetBox DCIM** plugin will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

---

## [1.3.0] — 2026-02-21

### Added
- Expanded to **171 tools** across **31 categories** (+101 new tools, +19 new categories)
- **High-Value categories**: Regions (6 tools), Site Groups (6), Locations (6), Device Roles (6), Rack Roles (6), Cables (4), Inventory Items (6)
- **Medium-Value categories**: Console Ports (5), Console Server Ports (5), Power Ports (5), Power Outlets (5), Power Panels (6), Power Feeds (5), Front Ports (5), Rear Ports (5), Device Bays (5), Module Types (6), Modules (4), Module Bays (5)
- Generic object resolver (`Resolve-NBGeneric`) for flexible name/slug/ID resolution across all new categories
- Color field support with color picker for Device Roles and Rack Roles
- Cable creation with automatic Device A/B + Interface A/B termination resolution
- Comprehensive port type selections for console, power, front, and rear ports
- Power draw tracking (maximum/allocated watts) for power ports
- Module management (types, bays, installed modules)
- Alphabetically sorted tool dropdown for easier navigation

### Changed
- Tag color display upgraded from color-hex.com links to inline color swatch bars (using HTML `style` attribute)
- Tag HTML tables now use full-width layout with increased cell padding

---

## [2.0.0] — 2026-02-20

### Added
- Expanded to **70 granular tools** across 12 categories (+46 new tools)
- **Manufacturers** (6 tools): List, Get by ID, Get by Name, Get by Description, Create, Delete
- **Device Types** (6 tools): List, Get by ID, Get by Model, Get by Description, Create, Delete
- **Platforms** (6 tools): List, Get by ID, Get by Name, Get by Description, Create, Delete
- **Contacts** (6 tools): List, Get by ID, Get by Name, Get by Description, Create, Delete
- **Contact Roles** (6 tools): List, Get by ID, Get by Name, Get by Description, Create, Delete
- **Contact Groups** (6 tools): List, Get by ID, Get by Name, Get by Description, Create, Delete
- **Contact Assignments** (4 tools): List, Get by ID, Create, Delete
- **Tags** (6 tools): List, Get by ID, Get by Name, Get by Description, Create, Delete
- Smart object resolution for Manufacturers (name/slug/ID), Contacts (name/ID), Contact Roles (name/slug/ID), Contact Groups (name/ID)
- Tenancy API integration for contact management
- Extras API integration for tag management
- Contact assignment support with priority levels (primary, secondary, tertiary, inactive)
- Tag color enhancements: color picker on create, clickable color links in HTML output, color name resolver for NetBox's 27 built-in colors

---

## [1.0.0] — 2026-02-20

### Added
- **24 granular tools** across 4 DCIM categories
- **Sites** (6 tools): List, Get by ID, Get by Name, Get by Description, Create, Delete
- **Devices** (6 tools): List, Get by ID, Get by Name, Get by Description, Create, Delete
- **Racks** (6 tools): List, Get by ID, Get by Name, Get by Description, Create, Delete
- **Interfaces** (6 tools): List, Get by ID, Get by Name, Get by Description, Create, Delete
- Smart object resolution for Sites (name/slug/ID), Device Types (model/ID), Device Roles (name/slug/ID), Devices (name/ID), and Racks (name/ID)
- Input from Previous Job support on all create and delete tools
- CSV and Markdown export for all list operations
- Case-insensitive partial matching on all search/filter operations
- Automatic PowerNetbox module installation on first run
- NetBox port support in URL configuration
- Structured output data for downstream workflow chaining

### Notes
- Standalone plugin extracted from the monolithic xyOps-Netbox plugin
- Requires PowerShell 7.0+ and NetBox 4.5
- Requires `NETBOX_URL` and `NETBOX_API_TOKEN` secrets in the xyOps Secret Vault
