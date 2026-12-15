ARG UBUNTU_VERSION=24.04

####################################
# Temporary image for building Duc #
####################################

FROM ubuntu:${UBUNTU_VERSION} AS build

ARG DUC_VERSION=1.4.6

RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends \
        build-essential \
        ca-certificates \
        checkinstall \
        curl \
        libcairo2-dev \
        libncursesw5-dev \
        libpango1.0-dev \
        libtokyocabinet-dev \
        pkg-config \
 && rm -rf /var/lib/apt/lists/*

# The checksum is duc-${DUC_VERSION}.tar.gz's, so a DUC_VERSION change needs a new one.
ADD --checksum=sha256:e91592e367f3f8be671899660756b25e2c37f316c42ebd2a36dd684be3e2f25a https://github.com/zevv/duc/releases/download/${DUC_VERSION}/duc-${DUC_VERSION}.tar.gz .

RUN tar xzf duc-${DUC_VERSION}.tar.gz \
 && cd duc-${DUC_VERSION} \
 && ./configure \
 && make -j"$(nproc)" \
 && checkinstall --install=no --default \
 && cp duc_${DUC_VERSION}-*.deb /duc.deb

###############################
# Final image for running Duc #
###############################

FROM ubuntu:${UBUNTU_VERSION}
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG BUILD_DATE
ARG VCS_REF
LABEL maintainer="Maximilian Köstler <maximilian@koestler.dev>" \
      org.label-schema.build-date=$BUILD_DATE \
      org.label-schema.vcs-url="https://github.com/MaximilianKoestler/duc-service.git" \
      org.label-schema.vcs-ref=$VCS_REF \
      org.label-schema.schema-version="1.0.0-rc1"

COPY --from=build /duc.deb /

RUN dpkg -i /duc.deb \
 && rm /duc.deb \
 && apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends \
        cron \
        fcgiwrap \
        libcairo2 \
        libpango-1.0 \
        libpangocairo-1.0-0 \
        libtokyocabinet9 \
        nginx \
 && rm -rf /var/lib/apt/lists/* \
 && rm -rf /var/www/html/* \
 && mkdir -p /database /scan

COPY app/nginx.conf /etc/nginx/nginx.conf
COPY app/ducrc /etc/ducrc

COPY app/duc.cgi /var/www/html/duc.cgi
COPY app/manual_scan.cgi /var/www/html/manual_scan.cgi
COPY app/log.cgi /var/www/html/log.cgi
COPY app/treemap.html app/treemap.cgi /var/www/html/
# d3 for the treemap, served from the image so the page loads no third-party script (ISC licence).
ADD --chmod=0644 --checksum=sha256:f2094bbf6141b359722c4fe454eb6c4b0f0e42cc10cc7af921fc158fceb86539 https://cdn.jsdelivr.net/npm/d3@7.9.0/dist/d3.min.js /var/www/html/d3.min.js

COPY app/startup.sh /startup.sh
COPY app/scan.sh /scan.sh
COPY app/manual_scan.sh /manual_scan.sh

# Default schedule: everyday at midnight
ENV SCHEDULE 0 0 * * *

EXPOSE 80

STOPSIGNAL SIGTERM

CMD ["/startup.sh"]
