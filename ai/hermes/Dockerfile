FROM nousresearch/hermes-agent:main-desktop

# Needs root to install packages (assumes a Debian/Ubuntu-based image)
USER root

RUN apt-get update \
 && apt-get install -y --no-install-recommends openssh-server openssh-client \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /run/sshd

# Hardened sshd config: key auth only
RUN printf '%s\n' \
      'PasswordAuthentication no' \
      'KbdInteractiveAuthentication no' \
      'PermitRootLogin prohibit-password' \
      'PubkeyAuthentication yes' \
    > /etc/ssh/sshd_config.d/10-hardened.conf

# Set this to the base image's original ENTRYPOINT (see note below).
# Leave empty if the base image has none.
ARG ORIG_ENTRYPOINT=""
ENV ORIG_ENTRYPOINT=${ORIG_ENTRYPOINT}

COPY docker-entrypoint-ssh.sh /usr/local/bin/docker-entrypoint-ssh.sh
RUN chmod +x /usr/local/bin/docker-entrypoint-ssh.sh

EXPOSE 22

ENTRYPOINT ["/usr/local/bin/docker-entrypoint-ssh.sh"]
CMD ["gateway", "run"]