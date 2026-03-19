FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

# Install build dependencies and runtime requirements
RUN apt-get update && apt-get install -y \
    build-essential \
    autoconf \
    automake \
    libtool \
    pkg-config \
    git \
    wget \
    curl \
    vim \
    # Munge for authentication
    munge \
    libmunge-dev \
    libmunge2 \
    # Database support
    libmariadb-dev \
    libmariadb-dev-compat \
    mariadb-client \
    # SSL/TLS
    libssl-dev \
    # PAM support
    libpam0g-dev \
    # HWLOC for topology
    libhwloc-dev \
    hwloc \
    # JSON support
    libjson-c-dev \
    # HTTP parser
    libhttp-parser-dev \
    # YAML support
    libyaml-dev \
    # JWT support
    libjwt-dev \
    # Lua support (for job submit plugins)
    liblua5.3-dev \
    lua5.3 \
    # CURL for REST API
    libcurl4-openssl-dev \
    # Readline for scontrol
    libreadline-dev \
    # LMDB for state save
    liblmdb-dev \
    # Dbus for systemd integration
    libdbus-1-dev \
    dbus \
    # Numa support
    libnuma-dev \
    # RRD for slurmctld
    librrd-dev \
    # Python for testing
    python3 \
    python3-pip \
    # Bzip2
    libbz2-dev \
    # Freeipmi for IPMI energy gathering
    libfreeipmi-dev \
    # Man pages
    man2html \
    # Sudo for user commands
    sudo \
    # Netcat for connectivity testing
    netcat-openbsd \
    # Event library (needed for PMIx)
    libevent-dev \
    # Flex for building
    flex \
    # Systemd and loginctl for linger mode support
    systemd \
    systemd-sysv \
    # SSH server for PAM testing
    openssh-server \
    # cgroup tools
    cgroup-tools \
    # uidmap for rootless containers
    uidmap \
    && rm -rf /var/lib/apt/lists/*

# Build and install PMIx from source
ARG PMIX_VERSION=4.2.9
RUN cd /tmp && \
    wget https://github.com/openpmix/openpmix/releases/download/v${PMIX_VERSION}/pmix-${PMIX_VERSION}.tar.gz && \
    tar xzf pmix-${PMIX_VERSION}.tar.gz && \
    cd pmix-${PMIX_VERSION} && \
    ./configure --prefix=/usr/local && \
    make -j$(nproc) && \
    make install && \
    ldconfig && \
    rm -rf /tmp/pmix-*

# Copy Slurm source code
COPY slurm /tmp/slurm-src

WORKDIR /tmp/slurm-src

# Build Slurm from source
RUN if [ -f "configure.ac" ] && [ ! -f "configure" ]; then \
        autoreconf -i; \
    fi && \
    ./configure \
        --prefix=/usr/local \
        --sysconfdir=/etc/slurm \
        --localstatedir=/var \
        --with-munge \
        --with-pmix=/usr/local \
        --with-hwloc \
        --with-json \
        --with-jwt \
        --with-yaml \
        --with-http-parser \
        --with-lua \
        --with-readline \
        --enable-pam \
        --enable-slurmrestd \
    && make -j$(nproc) \
    && make contrib \
    && make install \
    && make install-contrib \
    && ldconfig

# Ensure pam_slurm_adopt module is installed
RUN if [ ! -f /lib/x86_64-linux-gnu/security/pam_slurm_adopt.so ]; then \
        echo "Searching for pam_slurm_adopt.so..."; \
        find /tmp/slurm-src -name "pam_slurm_adopt.so" -type f; \
        find /usr -name "pam_slurm_adopt.so" -type f 2>/dev/null || true; \
        find /lib -name "pam_slurm_adopt.so" -type f 2>/dev/null || true; \
        if [ -f /tmp/slurm-src/contribs/pam_slurm_adopt/.libs/pam_slurm_adopt.so ]; then \
            cp /tmp/slurm-src/contribs/pam_slurm_adopt/.libs/pam_slurm_adopt.so /lib/x86_64-linux-gnu/security/; \
        elif [ -f /usr/local/lib/security/pam_slurm_adopt.so ]; then \
            cp /usr/local/lib/security/pam_slurm_adopt.so /lib/x86_64-linux-gnu/security/; \
        elif [ -f /usr/lib/x86_64-linux-gnu/security/pam_slurm_adopt.so ]; then \
            cp /usr/lib/x86_64-linux-gnu/security/pam_slurm_adopt.so /lib/x86_64-linux-gnu/security/; \
        else \
            echo "WARNING: pam_slurm_adopt.so not found (non-fatal)"; \
        fi; \
    fi && \
    if [ -f /lib/x86_64-linux-gnu/security/pam_slurm_adopt.so ]; then \
        chmod 755 /lib/x86_64-linux-gnu/security/pam_slurm_adopt.so && \
        ls -la /lib/x86_64-linux-gnu/security/pam_slurm_adopt.so; \
    fi

# Clean up build artifacts
RUN rm -rf /tmp/slurm-src

# Create slurm user and group
RUN groupadd -r -g 1001 slurm && \
    useradd -r -u 1001 -g slurm -d /var/lib/slurm -s /sbin/nologin slurm

# Create necessary directories
RUN mkdir -p /etc/slurm \
    /var/spool/slurm/ctld \
    /var/spool/slurm/d \
    /var/spool/slurmdbd \
    /var/log/slurm \
    /var/run/slurm \
    /run/munge \
    /etc/munge \
    /var/lib/munge \
    /var/log/munge

# Set ownership
RUN chown -R slurm:slurm /var/spool/slurm \
    /var/spool/slurmdbd \
    /var/log/slurm \
    /var/run/slurm && \
    chown -R munge:munge /etc/munge \
    /var/lib/munge \
    /var/log/munge \
    /run/munge

# Copy configuration files to both /etc/slurm and a pristine copy at /etc/slurm.dist
# The .dist copy ensures fresh configs survive the shared_config Docker volume
COPY config/slurm.conf /etc/slurm/slurm.conf
COPY config/slurmdbd.conf /etc/slurm/slurmdbd.conf
COPY config/cgroup.conf /etc/slurm/cgroup.conf

RUN mkdir -p /etc/slurm.dist && \
    cp /etc/slurm/slurm.conf /etc/slurm.dist/ && \
    cp /etc/slurm/slurmdbd.conf /etc/slurm.dist/ && \
    cp /etc/slurm/cgroup.conf /etc/slurm.dist/

# Set proper permissions on config files
RUN chmod 644 /etc/slurm/slurm.conf && \
    chmod 644 /etc/slurm/cgroup.conf && \
    chmod 600 /etc/slurm/slurmdbd.conf && \
    chown slurm:slurm /etc/slurm/slurmdbd.conf

# Create a test user
RUN useradd -m -s /bin/bash testuser && \
    echo "testuser:testpass" | chpasswd && \
    usermod -aG sudo testuser

# Configure SSH
RUN mkdir -p /var/run/sshd && \
    mkdir -p /run/sshd && \
    sed -i 's/#PermitRootLogin prohibit-password/PermitRootLogin yes/' /etc/ssh/sshd_config && \
    sed -i 's/#PasswordAuthentication yes/PasswordAuthentication yes/' /etc/ssh/sshd_config && \
    sed -i 's/UsePAM no/UsePAM yes/' /etc/ssh/sshd_config

# Create directory for PAM configuration templates
RUN mkdir -p /etc/pam.d.templates

# Copy PAM configuration templates
COPY config/pam.d/sshd /etc/pam.d.templates/sshd
COPY config/pam.d/password-auth /etc/pam.d.templates/password-auth
COPY config/pam.d/system-auth /etc/pam.d.templates/system-auth
COPY config/pam.d/postlogin /etc/pam.d.templates/postlogin

# Copy Slurm prolog/epilog scripts
COPY scripts/slurm.prolog /etc/slurm/slurm.prolog
COPY scripts/slurm.epilog /etc/slurm/slurm.epilog
COPY scripts/slurm.prolog_task /etc/slurm/slurm.prolog_task
RUN chmod 755 /etc/slurm/slurm.prolog /etc/slurm/slurm.epilog /etc/slurm/slurm.prolog_task && \
    cp /etc/slurm/slurm.prolog /etc/slurm.dist/ && \
    cp /etc/slurm/slurm.epilog /etc/slurm.dist/ && \
    cp /etc/slurm/slurm.prolog_task /etc/slurm.dist/

# Create directory for prolog logs
RUN mkdir -p /var/log/slurm && chown slurm:slurm /var/log/slurm

# Copy and set up entrypoint
COPY scripts/entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# Add slurm binaries to path
ENV PATH="/usr/local/bin:/usr/local/sbin:${PATH}"

# Expose SSH port
EXPOSE 22

ENTRYPOINT ["/entrypoint.sh"]
CMD ["/bin/bash"]
