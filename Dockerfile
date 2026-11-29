# gdrive-bridge: rclone + the uploader/mount/filestore scripts in one image.
# Servers only need deploy/docker-compose.yml, .env, jobs.conf and rclone.conf.
FROM rclone/rclone:1.68.2

ARG VERSION=dev
# Image name without tag, e.g. ghcr.io/shishirrsiam/gdrive-bridge (set by CI).
ARG IMAGE_REF=""

ENV GDRIVE_BRIDGE_VERSION=$VERSION \
    GDRIVE_BRIDGE_IMAGE_REF=$IMAGE_REF \
    RCLONE_CONFIG=/config/rclone/rclone.conf \
    TZ=Asia/Dhaka

COPY bin/ /app/
COPY deploy/ /deploy/
RUN chmod 0755 /app/*.sh /deploy/install.sh /deploy/scripts/*.sh \
    && rm -f /deploy/.env /deploy/jobs.conf

ENTRYPOINT ["/bin/sh", "/app/entrypoint.sh"]
CMD ["uploader"]
