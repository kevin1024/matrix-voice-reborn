FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    python3-pexpect ca-certificates build-essential perl file unzip \
    libx11-6 libxext6 libxtst6 libxi6 libxrender1 libxft2 libsm6 libice6 \
    libfontconfig1 libncurses5 libtinfo5 libusb-0.1-4 libglib2.0-0 \
    libgtk2.0-0 libstdc++6 libnss3 zlib1g && rm -rf /var/lib/apt/lists/*
