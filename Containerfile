FROM docker.io/rocm/dev-ubuntu-26.04:7.14.1-full@sha256:372e5efcd5c68bed44c4e3d13a57648634f669a34e7e8b4b756985c4e4fa4cdf

ENV DEBIAN_FRONTEND=noninteractive
ENV AMDGPU_TARGETS=gfx1201
ENV ROCM_PATH=/opt/rocm
ENV HIP_PATH=/opt/rocm
ENV LD_LIBRARY_PATH=/opt/rocm/lib:/opt/rocm/lib64

RUN apt-get update && apt-get install -y \
    git \
    cmake \
    ninja-build \
    build-essential \
    curl \
    libcurl4-openssl-dev \
    libgomp1 \
    python3 \
    python3-pip \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt

# Mainline llama.cpp supports the gemma4 architecture; tested at 38edfd25b
# (2026-12-17). Override with
# --build-arg LLAMA_CPP_REF=<sha|tag|master>.
ARG LLAMA_CPP_REF=38edfd25b
RUN git clone https://github.com/ggml-org/llama.cpp.git \
    && git -C llama.cpp checkout "${LLAMA_CPP_REF}"

WORKDIR /opt/llama.cpp

# Compile specifically for RX 9070 XT (gfx1201)
RUN cmake -S . -B build \
    -DGGML_HIP=ON \
    -DAMDGPU_TARGETS=gfx1201 \
    -DCMAKE_BUILD_TYPE=Release \
    -DLLAMA_CURL=ON \
    -DCMAKE_CXX_COMPILER=hipcc \
    -DCMAKE_C_COMPILER=amdclang \
    && cmake --build build --config Release -j16

ENV PATH="/opt/llama.cpp/build/bin:${PATH}"

WORKDIR /workspace

EXPOSE 8080

ENTRYPOINT ["llama-server"]
