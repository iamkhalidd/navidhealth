# Backups

The `backup` service in `docker-compose.prod.yml` backs up Navid every night
at 02:00 Lagos time, and once when it starts if the last good backup is
over a day old.

Each backup is:

- `navid-<stamp>-db.dump.gpg`: the whole database (`pg_dump`).
- `navid-<stamp>-files.tar.gz.gpg`: the stored record files.

Both are encrypted with `NAVID_BACKUP_KEY` (or `NAVID_DATA_KEY` if that isn't
set). Before a backup counts as good, it is restored into a scratch database
and checked. The container turns **unhealthy** when the last good backup is
over 26 hours old.

Backups stay 14 days in the `navid-backups` volume on the server. Set
`NAVID_BACKUP_REMOTE` to also copy them offsite and keep them there for 30 days.

> **Keep the key somewhere else.** Without `NAVID_BACKUP_KEY` /
> `NAVID_DATA_KEY` the backups can't be opened. Put a copy in a password
> manager, not only in Dokploy.

## Offsite copy

Any S3-style storage works (Cloudflare R2, Backblaze B2, Oracle Object
Storage, AWS S3). Make a private bucket and an access key that can only
use that bucket. Then set these in Dokploy's Environment tab:

```
NAVID_BACKUP_REMOTE=offsite:<bucket name>
NAVID_BACKUP_S3_PROVIDER=Cloudflare        # or AWS, Other ...
NAVID_BACKUP_S3_ENDPOINT=https://<account>.r2.cloudflarestorage.com
NAVID_BACKUP_S3_ACCESS_KEY=...
NAVID_BACKUP_S3_SECRET_KEY=...
```

## Checking and restoring

Run these on the server. The container is `navid-navid-mmp7jm-backup-1`.

```sh
C=navid-navid-mmp7jm-backup-1
sudo docker logs --tail 20 $C                    # last runs
sudo docker exec $C restore.sh list              # what backups exist
sudo docker exec $C backup.sh now                # back up right now
sudo docker exec $C restore.sh check latest      # test a restore, changes nothing
```

To replace the live database (this throws away what's there now):

1. Stop the API in Dokploy (or `sudo docker stop navid-navid-mmp7jm-api-1`).
2. `sudo docker exec $C restore.sh db <stamp> --yes`
3. Start the API again.

For offsite backups, run `restore.sh fetch <stamp>` first.

To restore the stored files, mount the files volume writable:

```sh
sudo docker run --rm --network navid-navid-mmp7jm_default \
  --env-file <(sudo docker exec $C env | grep -E '^(NAVID_BACKUP|PG|RCLONE)') \
  -v navid-navid-mmp7jm_navid-backups:/backups \
  -v navid-navid-mmp7jm_navid-files:/data \
  --entrypoint restore.sh navid-navid-mmp7jm-backup files <stamp> --yes
```

## If the whole server is gone

1. Set up a new server with Dokploy and this compose app, using the **same**
   `NAVID_DATA_KEY`, `NAVID_JWT_SECRET` and `POSTGRES_PASSWORD`.
2. Deploy once so the database starts empty.
3. Fetch the latest backup from offsite, then restore it with `db` and then
   `files` as above.
