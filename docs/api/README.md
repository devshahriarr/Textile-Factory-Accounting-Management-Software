# FCM API — Phase 1

`openapi.yaml` is the OpenAPI 3.1 contract for milestone 1a: 78 paths, 97 operations. It is the source for the typed client in the Next.js app and for the Laravel request/response classes.

| Area | Covered |
| --- | --- |
| Auth | Sign-in, 2FA challenge, sign-out, `/me`, password change |
| Users & roles | Users, roles, permissions, scopes, sessions, password reset |
| Parties | CRUD, opening balance, ledger, ageing, contra settlement |
| Accounts | Chart of accounts, vouchers |
| Catalog | Items, products, variants, sets, prices (single, bulk, history), cached sellables list |
| Units | Serial lookup with sell-ability check, history, label printing |
| Inventory | Stock, live availability, movements, adjustments, counts |
| Purchase | POs, GRNs, bills (with edit requests), returns, supplier payments |
| Sales | Invoices (confirm, edit request, cancel, versions, PDF, WhatsApp share), challans, returns, receipts |
| Approvals, audit, transfer, dashboards, public invoice link | Yes |

Production, payroll, assets, costing and full reports are specified with milestones 1b and 1c.

## Rules every endpoint follows

- Base path `/api/v1`; Sanctum SPA cookie session; `X-XSRF-TOKEN` header on writes.
- Every protected operation declares `x-permission`; the Laravel Policy must check exactly that name. Step 3's seed data contains the same list.
- Money and quantities travel as strings (`"2200.00"`, `"2.500"`).
- Document actions (`confirm`, `cancel`, `request-edit`) return `200` when applied and `202` when waiting for approval.
- Errors are RFC 7807 with a stable `code` (`STOCK_INSUFFICIENT`, `SERIAL_ALREADY_SOLD`, `PERIOD_CLOSED`, `SELF_APPROVAL_NOT_ALLOWED` …).

## Validate

```bash
pip install openapi-spec-validator
python -m openapi_spec_validator docs/api/openapi.yaml
```
