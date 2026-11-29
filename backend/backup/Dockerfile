# Nightly backups of the Navid database and stored files.
# Same Postgres major version as navid-db so pg_dump matches the server.
FROM postgres:18
RUN apt-get update \
 && apt-get install -y --no-install-recommends gnupg rclone ca-certificates \
 && rm -rf /var/lib/apt/lists/*
COPY backup.sh restore.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/backup.sh /usr/local/bin/restore.sh
ENTRYPOINT ["backup.sh"]
CMD ["loop"]
