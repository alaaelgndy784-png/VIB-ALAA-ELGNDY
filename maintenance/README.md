# VIB weighted-average cost repair (one time)
The December 21 manager and staff releases added moving-weighted purchase cost.
Earlier purchase invoices could have overwritten the average with the latest actual
purchase cost; upgrading the APK does not retroactively correct those snapshots.

## Offline audit
```sh
node --test maintenance/weighted-cost-repair.test.cjs
node maintenance/weighted-cost-repair.cjs /private/path/to/VIB-BACKUP.json
```
Add `--details` only when viewing results locally; never commit the backup or
detailed plan into this public repository. The audit never modifies backup files.

## Live repair
Use an authorized Firebase Admin environment for the `vib-sales` project, with
`firebase-admin` installed and Application Default Credentials configured.
Do not put credentials or customer data in source control. Pause invoice posting
and catalog edits during this one-time maintenance window, take a fresh backup,
and run the read-only audit first.

```sh
node maintenance/repair-live-weighted-cost.cjs
node maintenance/repair-live-weighted-cost.cjs --apply --confirm=FINGERPRINT_FROM_LIVE_AUDIT
```

The confirmed pass changes only verified sale line cost snapshots and verified
catalog average cost plus associated average-cost markers. It creates an audit
record per product in settings. Every product transaction rereads the matching
stock movements, source invoices, product and stocks; a changed plan aborts that
transaction. It never changes invoice totals, prices charged to customers,
quantities, ledger balances, cash, purchase costs or receipts. If interrupted,
rerun the dry run and review the remaining plan rather than repeating an old hash.
Manual adjustments, edited purchases, ambiguous movement chronology, unverified
opening stock, and incomplete or returned invoice history are not guessed.
Excluded cases need separate review. The number of candidates is a lower bound,
not a full certification of historical accounts.

The staff 0.2.62 backend deployment must also succeed before the employee
purchase workflow can be considered fully coordinated. Keep both existing APK
package identities; do not restore a full historical backup over live data.
