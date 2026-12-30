# 多阶段构建 Dockerfile，用于构建多架构的 Fast DDS 3.6.0 基础镜像

# ============================================
# 阶段一：构建阶段 (Builder)
# ============================================
# 基础镜像会自动适配目标架构 (amd64 或 arm64)
FROM docker.m.daocloud.io/library/ubuntu:22.04 AS builder

# 设置环境变量，避免在安装过程中出现交互式界面
ENV DEBIAN_FRONTEND=noninteractive

# 使用构建参数 TARGETARCH，Buildx 会自动注入该值
ARG TARGETARCH

RUN echo "安装依赖库..."

RUN sed -i s@/archive.ubuntu.com/@/mirrors.aliyun.com/@g /etc/apt/sources.list \
  && apt-get clean \
  && apt-get update \
  && apt-get install -y --fix-missing --no-install-recommends \
    build-essential libc6-dev zlib1g-dev nano \
    libssl-dev

#安装cmake3.31.12

RUN mkdir -p /opt/cmake3.31.12

# 根据架构复制对应的 .sh 安装包
COPY cmake-3.31.12-linux-${TARGETARCH}.sh /opt/cmake3.31.12/

# 拷贝Openssl 4.0.1安装包
COPY openssl-4.0.1.tar.gz /opt/

WORKDIR /opt/cmake3.31.12

# 安装 CMake，清理安装包rm cmake-3.31.12-linux-${TARGETARCH}.sh
RUN chmod +x cmake-3.31.12-linux-${TARGETARCH}.sh && \
    ./cmake-3.31.12-linux-${TARGETARCH}.sh --skip-license --prefix=/usr/local

#打印cmake版本
RUN echo "打印cmake版本信息..."
RUN cmake --version

# 2. 创建工作目录并拷贝 Fast DDS 3.6.0 代码

RUN echo "拷贝FastDDS 3.6.0工程..."

COPY fastdds3.6.0 /opt/fastdds3.6.0

# 可选：验证文件存在
RUN echo "验证文件拷贝..."
RUN ls -la /opt/fastdds3.6.0/thirdparty/foonathan-memory/CMakeLists.txt

RUN echo "验证文件拷贝完成"

# 3. 编译foonathan-memory
RUN echo "编译foonathan-memory..."

WORKDIR /opt/fastdds3.6.0/thirdparty/foonathan-memory/build

RUN cmake ../ -DFOONATHAN_MEMORY_BUILD_EXAMPLES=OFF -DFOONATHAN_MEMORY_BUILD_TESTS=OFF -DCMAKE_INSTALL_PREFIX=/opt/fastdds3.6.0/thirdparty/install -DCMAKE_BUILD_TYPE=Release
RUN cmake --build . --target install --config Release

RUN echo "编译foonathan-memory完成"

# 4. 编译fastcdr
RUN echo "编译fastcdr..."

WORKDIR /opt/fastdds3.6.0/thirdparty/fastcdr/build

RUN cmake ../ -DCMAKE_INSTALL_PREFIX=/opt/fastdds3.6.0/thirdparty/install
RUN cmake --build . --target install --config Release

RUN echo "编译fastcdr完成"

# 5. 编译tinyxml2
RUN echo "编译tinyxml2..."

WORKDIR /opt/fastdds3.6.0/thirdparty/tinyxml2/build

RUN cmake ../ -DCMAKE_INSTALL_PREFIX=/opt/fastdds3.6.0/thirdparty/install
RUN cmake --build . --target install --config Release

RUN echo "编译tinyxml2完成"

# 6. 编译Openssl 4.0.1，保留旧版本。可以用提升速度 RUN make -j4

RUN echo "编译Openssl 4.0.1"

WORKDIR /opt

RUN tar -zxvf openssl-4.0.1.tar.gz

WORKDIR /opt/openssl-4.0.1

RUN ./config --prefix=/usr/local/openssl4 \
         --openssldir=/etc/tmpssl4 \
         no-shared \
         zlib-dynamic \
         -Wno-error=implicit-function-declaration \
         -Wno-error=implicit-int
		 
RUN make

RUN make install

RUN echo "编译Openssl 4.0.1完成"

# 6.1 配置OpenSSL环境变量
ENV PATH=/usr/local/openssl4/bin:$PATH

ENV LD_LIBRARY_PATH=/usr/local/openssl4/lib64:$LD_LIBRARY_PATH

# 7. 编译fastdds，如果要开启日志添加参考-DLOG_NO_INFO=OFF -DFASTDDS_ENABLE_INFO_LOG=ON -DINTERNAL_DEBUG=ON，config指向Debug
RUN echo "编译fastdds..."

WORKDIR /opt/fastdds3.6.0/build

RUN cmake ../ -DCMAKE_INSTALL_PREFIX=/opt/fastdds3.6.0/install -DCMAKE_PREFIX_PATH="/opt/fastdds3.6.0/thirdparty/asio/asio;/opt/fastdds3.6.0/thirdparty/install" -DOPENSSL_ROOT_DIR="/usr/local/openssl4" -DSECURITY=ON -DLOG_NO_INFO=OFF -DFASTDDS_ENABLE_INFO_LOG=ON -DINTERNAL_DEBUG=ON -DCOMPILE_EXAMPLES=ON -DCMAKE_BUILD_TYPE=Debug
RUN cmake --build . --target install

RUN echo "编译fastdds完成"

# 8. 编译statistics-backend
RUN echo "编译statistics-backend..."

WORKDIR /opt/fastdds3.6.0/thirdparty/statistics-backend/build

RUN cmake ../ -DCMAKE_INSTALL_PREFIX=/opt/fastdds3.6.0/thirdparty/install -DCMAKE_PREFIX_PATH="/opt/fastdds3.6.0/install;/opt/fastdds3.6.0/thirdparty/install"
RUN cmake --build . --target install --config Release

RUN echo "编译statistics-backend完成"

# 9. 复制so到/usr/lib

RUN echo "拷贝so库到/usr/lib..."

WORKDIR /opt

RUN find /opt/fastdds3.6.0 -name "*.so*" -exec cp -P {} /usr/lib/ \;

RUN echo "拷贝so库到/usr/lib完成"

# 10. 复制so到/opt/fastdds3.6.0/alllib

RUN mkdir -p /opt/fastdds3.6.0/alllib

RUN find /opt/fastdds3.6.0 -name "*.so*" -exec cp -P {} /opt/fastdds3.6.0/alllib \;

RUN echo "拷贝so库到/opt/fastdds3.6.0/alllib完成"

# 11. 设置容器默认入口，启动一个 bash shell

CMD ["/bin/bash"]