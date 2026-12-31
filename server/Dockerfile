# The dedicated server's image (docs/dedicated-server-plan.md, §11): the Linux
# export, run headless. server/build.sh makes the export and builds this.
FROM ubuntu:24.04

# Certificates for the telemetry and stop requests; Godot dlopens fontconfig.
RUN apt-get update \
	&& apt-get install -y --no-install-recommends ca-certificates libfontconfig1 \
	&& rm -rf /var/lib/apt/lists/* \
	&& useradd --create-home mitts

COPY build/ /mitts/
USER mitts
WORKDIR /mitts

# DedicatedServer.DEFAULT_PORT. The match itself comes in MITTS_MATCH_CONFIG.
EXPOSE 24600/udp
# By the line, because a release build otherwise keeps its log until it exits.
ENTRYPOINT ["stdbuf", "-oL", "./mitts.x86_64", "--headless", "--audio-driver", "Dummy", "--", "--server"]
