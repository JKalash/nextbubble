# Recovery drill for private EU staging

**Keep the service stopped during recovery. Never point a task at a restored backup.** [The store](../Service/store.mjs) deletes accounts, sessions and usage together. Its [pending Apple revocations](../Service/Apple.md#account-deletion-and-delayed-revocation) expire and cannot serve as a deletion journal. A stale copy can replay an obsolete token revocation against someone who has signed back in. Keep retry workers stopped until the restored queue is reconciled through the cutover. A backup can contain a valid session for someone who later withdrew consent. The Apple grant check can wait up to 24 hours, and changing the master key does not invalidate session digests.

This procedure is for an approved **disposable, free staging pilot**. It starts everyone over, including active testers. It loses per-account allowances, duplicate-request records and stored grants. It cannot preserve paid access. If that loss is unacceptable or the environment contains paid customers, stop and escalate to the service owner before cutover.

## Rehearse locally

Use PostgreSQL 17 tools on PATH, a supported Node version from [Service/package.json](../Service/package.json), and the installed Service dependencies. Run as an ordinary local user from the repository root.

```sh
bash Deployment/rehearse-recovery.sh
```

The script takes no arguments. It initializes a private temporary cluster with TCP disabled and a Unix socket inside a private directory. It clears inherited connection settings, uses a disposable master key, and runs the actual service storage code against three scratch databases. It generates every identity locally. It uses no AWS, Apple or model endpoints. On exit it stops the cluster and removes the scratch directory and dump. A failed shutdown leaves the directory for inspection.

| Check | Expected result |
| --- | --- |
| Source after the backup | One account deleted in the app, one grant revoked, one session signed out, one session still active. The challenge has been consumed and four requests reserved. |
| Quarantined custom-format dump restored with pg_restore | The runtime role lacks database access. A test owner can still validate all four old tokens and consume the old challenge. Only three reservations appear in the global total. |
| New database initialized from reviewed schema | No accounts, grants, sessions, challenges or per-account usage. All four old tokens and the old challenge fail. Only the verified daily count transfers from the stopped source. |
| Fresh synthetic sign-in | The same active tester gets the expected opaque ID. Their old token still fails. A fifth reservation fails at the global limit of four. |

All four checks must pass. Any failure exits nonzero. The limit of four belongs only to the fixture. The drill tests logical restore and isolation. It does not measure RDS recovery time, Apple revocation, actual provider charges or regional failover.

## Operator checklist

1. **Contain.** Record the incident time in UTC, last reliable write and proposed restore point. Confirm the staging account and Ireland region. Use the [deployment controls](README.md) to set `EnableAfterReview=no`, stop other writers and confirm traffic has drained. Keep sales disabled. Check for pending deletions and Apple events. Do not copy tokens, identities or grants into tickets.
2. **Quarantine.** After approval of cost and retention, restore a trusted backup to a separate encrypted private destination. Restrict its network to the isolated operator host before it starts. Exclude runtime tasks, the load balancer and testers. Treat restored passwords as live. Block runtime login there, inspect effective access and use verified database TLS. Keep the existing source isolated. Never use a real dump with the local script.
3. **Choose the recovery boundary.** If the latest source is intact, prefer repairing the service while retaining that source and its newer deletions. For a disposable reset, obtain explicit authorization for the loss described above. Resolve any pending Apple grant revocations and account deletion obligations with the owner. Discarding database access alone cannot revoke an Apple grant. If a trustworthy decision is impossible, keep the service off.
4. **Build a clean candidate.** Create a separate empty database from [schema.sql](../Service/schema.sql) and [runtime.sql](runtime.sql) using the reviewed release. Set new runtime database credentials through the operator secret flow. Protect the approved master key. A clean database issues fresh device profile IDs, so a new login cannot reopen old local chat history. Never copy account, grant, session, challenge or usage rows from the restore. Use the count check below before signing anyone in.
5. **Reconcile spend.** Compare UTC request totals against the final stopped source or an independently verified reservation count. Preserve only reviewed `daily_budget` totals inside the current retention window. Provider cost and request reservations differ. A stale snapshot alone cannot establish today's remaining allowance. If the total is unknown, leave requests disabled through the UTC rollover and review the incident's spend before opening a fresh window. Prevent clients from replaying pending requests after the loss of duplicate records.
6. **Test privately.** Use an isolated one-off task connected only to the clean candidate. Restrict its inbound traffic to the recovery operator and leave the normal service stopped. Verify the fresh database identity, TLS, restricted role, alarm state, disabled purchases and daily cap. Use a disposable test identity to check that a pre-incident token fails with 401, a new sign-in succeeds, and deleting the test account invalidates its session. Never send real test credentials to the quarantine or record them in command history. A successful readiness probe alone proves only that the database is reachable.
7. **Cut over or stop.** After review, update the runtime connection secret to the candidate, start the approved image and verify task health through the VPN. Require fresh sign-in and explain the reset to testers before reopening the pilot. On any failure, stop tasks and re-isolate the candidate. A rollback must never re-enable stale sessions. Record elapsed recovery time, lost writes, approvals and aggregate check results. Inventory the source, quarantine, copies and retained snapshots. Assign each an owner and approved disposal date, accounting separately for the template's seven days of automated backups and snapshots on replacement or deletion.

Before any fresh sign-in, all four counts in the candidate must be zero.

```sql
SELECT (SELECT count(*) FROM accounts) AS accounts,
       (SELECT count(*) FROM sessions) AS sessions,
       (SELECT count(*) FROM challenges) AS challenges,
       (SELECT count(*) FROM usage) AS usage;
```

The login limit uses temporary counts per source and minute. Exclude temporary counters and one-use practice challenges from logical dumps with `--exclude-table-data=public.login_windows --exclude-table-data=public.practice_challenges --exclude-table-data=public.pilot_access`. Keep the table definitions. Quarantine drops all tester access. Reissue only with fresh approval. On a recovered candidate, confirm zero rows before taking traffic. Account deletion retries and the daily budget must survive a complete recovery. Temporary login counts can reset. For complete recovery, preserve `practice_keys` and `practice_budget` at the verified cutoff. Quarantine clears `practice_challenges`. If continuity of signed counters or budget rows is uncertain, keep sponsorship off. Do not bring stale registrations or spend windows into a fresh empty candidate.

## Recovery with current account state

Run `bash Deployment/rehearse-archive.sh` for the separate local rehearsal that retains eligible accounts. It uses [PostgreSQL continuous archiving](https://www.postgresql.org/docs/17/continuous-archiving.html), a verified physical backup and a continuous sequence of write-ahead log segments stored outside that backup. All data is fictional. It requires the server tools including pg_basebackup and pg_verifybackup. Only the test API uses TCP, on loopback. The database uses a private socket.

1. Prepare 10,000 accounts with four simulated purchases and one synthetic installation. Reserve one practice attempt before backup and eleven more after it. After quarantine verify the original challenge is dead, the signed counter is 12, and neither a replay nor a thirteenth attempt can change the total of 15 reservations. Verify the backup. Commit deletions, a revocation, sign-out, deletion followed by reauthorization, usage and a refund after the backup.
2. With no remaining application connections, disable runtime login, record a unique [recovery target](https://www.postgresql.org/docs/17/runtime-config-wal.html#RUNTIME-CONFIG-WAL-RECOVERY-TARGET) and finish archiving the segment containing that marker. Stop the source.
3. Prove an incomplete archive fails to reach the target. Restore a separate candidate with the full archive. Require the exact marker, completion of recovery and disabled runtime access. Replay also restores the runtime role's disabled state.
4. In isolation, [quarantine the candidate](quarantine.sql) in one transaction. This invalidates every session and challenge, clears temporary login counters and removes paid access until fresh verification. It retains encrypted grants, current purchase references, duplicate guards, account usage and aggregate limits. The SQL rejects a runtime role that can still log in. It cannot verify the archive, marker, other writers or network isolation by itself.
5. Check the expected 9,998 accounts. Confirm a queued Apple revocation survives replay, blocks the old subject from signing in, then succeeds on a synthetic retry without restoring the erased account. Verify the returning account has its stable ID and no old purchase, the new Apple grant replaces the old one, the expired purchase receives no access and only the active one passes a simulated recheck. Confirm the refunded request stays free, an earlier request cannot spend twice and the daily total still includes the deleted user's reservation.

The log in this test shares a temporary disk with the backup. It demonstrates replay through a known, planned cutover. It does not cover loss of the latest log segment during an unexpected outage, compromised storage, logical corruption or pending external notifications. Keep the free pilot on the disposable procedure above. Do not copy the fixture's shell archive command, privileges or synthetic trust settings into a hosted environment.

## Remaining release gate

For a non-disposable service, establish a recovery source independent of the backup that can account for every deletion, revocation and later reauthorization through the cutover. Verify completeness and event ordering, including a deletion followed by a fresh sign-in. Test session invalidation, grant handling, entitlement revalidation, usage reconciliation and duplicate prevention before attaching any restored state. Agree on maximum recovery time and acceptable data loss, then measure both in an approved private infrastructure rehearsal.
