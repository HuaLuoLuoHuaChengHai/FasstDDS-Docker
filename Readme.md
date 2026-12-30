# Fast DDS 调研与部署指南

Fast DDS（eProsima Fast DDS）是高性能 DDS 中间件，支持发布/订阅、跨平台、多语言与安全插件。本文整理 Fast DDS 在 Windows、Linux、Docker 下的编译、Java/JNI 接入、Security/SM4 改造、监控与常见问题。

---

## 1. 源码与参考

- Fast DDS Releases：<https://github.com/eProsima/Fast-DDS/releases>
- Fast DDS 开发手册：<https://fast-dds.docs.eprosima.com/_/downloads/en/v3.6.0/pdf/>
- 参考博客：
  - <https://blog.csdn.net/haokan123456789/article/details/152356519>
  - <https://www.cnblogs.com/shawn-meng/p/18856436>
  - <https://blog.csdn.net/zmxzmx110/article/details/148026773>
  - <https://cloud.tencent.com/developer/article/2543843>
  - <https://blog.csdn.net/BGK112358/article/details/156904401>

---

## 2. Java 接入方案

### 2.1 方式一：Fast-DDS-Gen 生成 Java/JNI（推荐）

Fast-DDS-Gen 是 IDL 生成工具，可生成 Java 与 JNI 代码。

#### 步骤概览

1. 下载 Fast-DDS-Gen 源码，调整 `.stg` 模板路径。
2. 修改 `JavaType.stg`，去掉 setter/getter 生成，或生成后在 Java 中补两个方法。
3. 使用 `gradlew.bat assemble` 编译 Fast-DDS-Gen。
4. 使用 `fastddsgen` 生成 Java 与 JNI 示例代码。
5. 安装 vcpkg、gtest。
6. 配置 CMake 的 Java/JNI 引用。
7. 改造生成的 JNI `.hpp/.cxx`，适配 Fast DDS 新版本语法。
8. 修改 `CMakeLists.txt`，加入 JNI 源文件并导出 DLL。
9. 改造生成的 `HelloWorldPubSub.java`。
10. 用 Dependency Walker / dumpbin 检查 JNI 导出。
11. 编写 Java 测试，验证单机与跨机收发。

#### 生成 Java 代码

```bash
fastddsgen.bat -example CMake -package com.xykj.fastdds.gen -language java HelloWorld.idl
```

生成：

```text
HelloWorld.java
HelloWorldPubSub.java
```

#### 安装 vcpkg 与 gtest

```powershell
cd D:\
git clone https://github.com/microsoft/vcpkg.git
cd vcpkg
.\bootstrap-vcpkg.bat

.\vcpkg install gtest:x64-windows
```

#### CMake 配置 JNI

```cmake
# 仅在自动查找无效时使用，作为备选方案
set(JAVA_HOME "C:/Program Files/Java/jdk-17.0.19" CACHE PATH "Path to JDK")
set(JAVA_INCLUDE_PATH "${JAVA_HOME}/include")
set(JAVA_INCLUDE_PATH2 "${JAVA_HOME}/include/win32")
find_package(JNI REQUIRED)
```

```bash
cmake .. -DCMAKE_PREFIX_PATH="D:\fastdds\Fast-DDS\install;D:\fastdds\Fast-DDS\thirdparty\install;D:\vcpkg\vcpkg\packages\gtest_x64-windows" -DBUILD_SHARED_LIBS=ON
cmake --build . --config Release
```

#### 检查 DLL 导出

```bash
dumpbin /exports HelloWorld_lib.dll | findstr participant
dumpbin /exports HelloWorld_lib.dll | findstr "create_participant"
```

建议使用 Dependency Walker 检查完整依赖，JNI 导出一般在导出表最后面。

#### Fast-DDS-Gen 改造要点

1. 改造 Fast-DDS Gen 工程，调整模块解析，添加绝对路径。
2. 将 `javah` 替换为 `javac`（JDK 17 已合并）。
3. 修复包创建的小 bug。
4. 重新编译 Fast-DDS Gen。
5. 使用旧语法模板生成 C/Java 代码：
   - `JavaSource.stg`：去掉 String 类型 setter/getter 生成，后续在 IDEA 补全。
   - `JNISource.stg`：旧语法模板，包含头文件、字典变量。

`JavaSource.stg` 示例：

```text
$struct.members : { member |
    $if(!member.typecode.isType_e)$
    public void set$member.javaName$($member.typecode.javaTypename$ $member.name$)
    {
        $member.name$_ = $member.name$;
    }
    $endif$

    public $member.typecode.javaTypename$ get$member.javaName$()
    {
        return $member.name$_;
    }

    }; separator="\n"$
```

#### 改造 JNI 文件

改造：

```text
HelloWorldPubSubJNII.hpp
HelloWorldPubSubJNI.cxx
```

常见问题：

1. `class` 重复定义：删除第一个定义，把方法移到第二个定义中。
2. 旧语法升级：参考 Fast DDS 源码确认 API 是否存在，常用参数替换。
3. 修改 `CMakeLists.txt`，加入 Java JNI 引用和 `HelloWorldPubSubJNI.cxx`，让导出 DLL 支持 JNI 调用。
4. 改造生成的 `HelloWorldPubSub.java`。
5. 使用 Dependency Walker 检查 JNI 是否暴露成功。
6. 编写 Java 代码测试单机数据收发。
7. 测试不同机器之间收发功能。

#### 新语法常用头文件

```cpp
#include "HelloWorldPubSubJNII.hpp"

#include <fastdds/dds/domain/DomainParticipant.hpp>
#include <fastdds/dds/domain/DomainParticipantFactory.hpp>
#include <fastdds/dds/domain/qos/DomainParticipantQos.hpp>
#include <fastdds/dds/subscriber/Subscriber.hpp>
#include <fastdds/dds/subscriber/DataReader.hpp>
#include <fastdds/dds/subscriber/SubscriberListener.hpp>
#include <fastdds/dds/subscriber/SampleInfo.hpp>
#include <fastdds/dds/topic/TopicDataType.hpp>
#include <fastdds/dds/topic/Topic.hpp>
#include <fastdds/dds/core/ReturnCode.hpp>

// 必要头文件（提供 MD5、CDR 常量等）
#include <fastdds/utils/md5.hpp>
#include <fastdds/rtps/common/Types.hpp>

#include <fastcdr/FastBuffer.h>
#include <fastcdr/Cdr.h>

#include <cstdlib>
#include <cstring>
```

### 2.2 方式二：RTI Connext DDS（收费）

1. 安装 RTI，申请 license。
2. 使用 `rtiddsgen -language Java <IDL文件路径>` 生成 Java 代码。
3. 将 `lib` 放到 `system32` 下，`rti_license.dat` 放到代码根目录。
4. 其余按 RTI 官方文档配置。

> 缺点：商业授权收费。

---

## 3. Windows 编译 Fast DDS

### 3.1 环境准备

- CMake 3.31.11
- Visual Studio 2019/2022（MSVC 工具链）
- Git
- OpenSSL Win64
- Qt 6.8（编译 monitor 时需要）
- vcpkg（可选）

```bat
msiexec /i "D:\fastdds\安装包\cmake-3.31.11-windows-x86_64.msi"
chcp 65001
```

### 3.2 编译 foonathan-memory

> 需要同时生成 Release 和 Debug 两个版本的 lib。

```bash
cmake ../ -A x64 -DFOONATHAN_MEMORY_BUILD_EXAMPLES=OFF -DFOONATHAN_MEMORY_BUILD_TESTS=OFF -DCMAKE_INSTALL_PREFIX=D:\fastdds\Fast-DDS\thirdparty\install -DCMAKE_BUILD_TYPE=Release
cmake --build . --target install --config Release
cmake --build . --target install --config Debug
```

### 3.3 编译 fastcdr

```bash
cmake ../ -A x64 -DCMAKE_INSTALL_PREFIX=D:\fastdds\Fast-DDS\thirdparty\install
cmake --build . --target install --config Release
```

### 3.4 编译 tinyxml2

```bash
cmake ../ -A x64 -DCMAKE_INSTALL_PREFIX=D:\fastdds\Fast-DDS\thirdparty\install
cmake --build . --target install --config Release
```

### 3.5 编译 Fast DDS Statistics Backend

```bash
git submodule add https://github.com/eProsima/Fast-DDS-statistics-backend.git thirdparty/statistics-backend

cmake ../ -A x64 -DCMAKE_INSTALL_PREFIX=D:\fastdds\Fast-DDS\thirdparty\install
cmake --build . --target install --config Release
```

Linux 下需指定 Fast DDS 位置：

```bash
-DCMAKE_PREFIX_PATH="D:\fastdds\Fast-DDS\install;D:\fastdds\Fast-DDS\thirdparty\install"
```

重新配置 statistics-backend 时加上：

```bash
-DCMAKE_CXX_FLAGS="/utf-8"
```

### 3.6 编译 Fast DDS Monitor

> 需要 Qt 6.8，QML 有版本要求。

使用 Qt MSVC 窗口工具：

```bash
cmake ../ -A x64 -DCMAKE_INSTALL_PREFIX=D:\fastdds\Fast-DDS-monitor\install -DCMAKE_PREFIX_PATH="D:\fastdds\Fast-DDS\install;D:\fastdds\Fast-DDS\thirdparty\install" -DQt6_DIR="D:\Qt\6.8.3\msvc2022_64\lib\cmake\Qt6"
cmake --build . --target install --config Release
```

缺少 DLL 时，使用 Dependency Walker 检查。常见缺失：

```text
Qt6Charts.dll
fastdds_statistics_backend-2.5.dll
Qt6Widgets.dll
Qt6Quick.dll
```

从 Qt、statistics_backend 安装目录拷贝到 `fastdds_monitor.exe` 同目录，或执行：

```bat
windeployqt D:\fastdds\Fast-DDS-monitor\install\bin\fastdds_monitor.exe --qmldir D:\fastdds\Fast-DDS-monitor\qml --no-patchqt --compiler-runtime
```

### 3.7 编译 Fast DDS

使用 MSVC 命令窗口。若出现 X509 语法问题，修改：

```text
PKIDH.cpp
Permissions.cpp
FileProvider.cpp
```

需要开启日志时：

```bash
-DLOG_NO_INFO=OFF
-DFASTDDS_ENABLE_INFO_LOG=ON
-DINTERNAL_DEBUG=ON
```

完整编译命令示例：

```bash
cd Fast-DDS
mkdir build
cd build

cmake ../ -A x64 ^
  -DCMAKE_INSTALL_PREFIX=D:\fastdds\Fast-DDS\install ^
  -DCMAKE_PREFIX_PATH="D:\fastdds\Fast-DDS\thirdparty\asio\asio;D:\fastdds\Fast-DDS\thirdparty\install" ^
  -DSECURITY=ON ^
  -DLOG_NO_INFO=OFF ^
  -DFASTDDS_ENABLE_INFO_LOG=ON ^
  -DINTERNAL_DEBUG=ON ^
  -DCOMPILE_EXAMPLES=ON ^
  -DOPENSSL_ROOT_DIR="D:\openssl\OpenSSL-Win64" ^
  -DCMAKE_CXX_FLAGS="/utf-8 /EHsc /WX-"

cmake --build . --target install --config Release
cmake --build . --target install --config Debug
```

仅禁用 TLS 传输层安全：

```bash
-DNO_TLS=ON
```

指定 OpenSSL 路径：

```bash
-DOPENSSL_ROOT_DIR="C:\Program Files\OpenSSL-Win64"
```

指定 foonathan_memory：

```bash
-DFOONATHAN_MEMORY_LIBRARY=D:/fastdds/Fast-DDS/thirdparty/install/lib/foonathan_memory-0.7.4.lib
```

跳过 gtest：

```bash
-DBUILD_TESTS=OFF
```

如果编译失败，删除 `build` 下内容后重新执行 CMake。

### 3.8 Fast DDS 日志显示

1. 添加开启日志参数，并以 Debug 方式构建。
2. 在 `main.cpp` 中添加：

```cpp
Log::SetVerbosity(Log::Info);
```

3. 使用 `Log::Flush();` 强制刷新。
4. 也可重定向追加到文件。

### 3.9 搜索命令

```bat
findstr /s /m "receive(" *.qml
findstr /s /m "Authentication plugin not configured" *.*
findstr /s /n /c:"物联网协议仿真与测试平台" *.cpp
```

### 3.10 profile.xml 开启日志示例

```xml
<?xml version="1.0" encoding="UTF-8" ?>
<profiles xmlns="http://www.eprosima.com" >
    <log>
        <consumer>
            <class>StdoutConsumer</class>
            <verbosity>Info</verbosity>
        </consumer>
        <consumer>
            <class>FileConsumer</class>
            <file_path>fastdds_error.log</file_path>
            <verbosity>Error</verbosity>
        </consumer>
    </log>

    <participant profile_name="hello_world_participant_profile" is_default_profile="true">
        <domainId>0</domainId>
        <rtps>
            <name>hello_world_participant</name>
        </rtps>
    </participant>

    <data_writer profile_name="hello_world_datawriter_profile" is_default_profile="true">
        <qos>
            <durability>
                <kind>TRANSIENT_LOCAL</kind>
            </durability>
            <reliability>
                <kind>RELIABLE</kind>
            </reliability>
        </qos>
        <topic>
            <historyQos>
                <kind>KEEP_LAST</kind>
                <depth>100</depth>
            </historyQos>
            <resourceLimitsQos>
                <max_samples>100</max_samples>
                <max_instances>1</max_instances>
                <max_samples_per_instance>100</max_samples_per_instance>
            </resourceLimitsQos>
        </topic>
        <times>
            <heartbeat_period>
                <sec>0</sec>
                <nanosec>100000000</nanosec>
            </heartbeat_period>
        </times>
    </data_writer>

    <data_reader profile_name="hello_world_datareader_profile" is_default_profile="true">
        <qos>
            <durability>
                <kind>TRANSIENT_LOCAL</kind>
            </durability>
            <reliability>
                <kind>RELIABLE</kind>
            </reliability>
        </qos>
        <topic>
            <historyQos>
                <kind>KEEP_LAST</kind>
                <depth>100</depth>
            </historyQos>
            <resourceLimitsQos>
                <max_samples>100</max_samples>
                <max_instances>1</max_instances>
                <max_samples_per_instance>100</max_samples_per_instance>
            </resourceLimitsQos>
        </topic>
    </data_reader>
</profiles>
```

### 3.11 Fast DDS Monitor 初始化示例

```cpp
#include <fastdds_statistics_backend/StatisticsBackend.h>
#include <iostream>

int main() {
    // 初始化监控器，监听域 0
    auto monitor_id = eprosima::statistics_backend::StatisticsBackend::init_monitor(0);

    // 可选：等待发现实体并收集数据
    std::this_thread::sleep_for(std::chrono::seconds(5));

    // 获取域视图
    auto graph = eprosima::statistics_backend::StatisticsBackend::get_domain_view_graph(0);

    std::cout << "Domain graph obtained." << std::endl;
    return 0;
}
```

Monitor 实体类型参考：

```text
D:\fastdds\Fast-DDS\thirdparty\statistics-backend\include\fastdds_statistics_backend\types\types.hpp
D:\fastdds\Fast-DDS\thirdparty\statistics-backend\examples\cpp\HelloWorldExample\Monitor.cpp
D:\fastdds\Fast-DDS\thirdparty\statistics-backend\src\cpp\StatisticsBackend.cpp
D:\fastdds\Fast-DDS-monitor\src\backend\SyncBackendConnection.cpp
D:\fastdds\Fast-DDS-monitor\src\model\ListItem.cpp
D:\fastdds\Fast-DDS\thirdparty\statistics-backend\src\cpp\StatisticsBackendData.cpp
```

---

## 4. Docker 多架构构建 Fast DDS

### 4.1 环境准备

- Ubuntu 22.04
- Docker
- Docker buildx
- binfmt_misc

修改 Docker 镜像源 `/etc/docker/daemon.json`：

```json
{
  "registry-mirrors": [
    "https://docker.xuanyuan.me",
    "https://docker.1ms.run",
    "https://docker.m.daocloud.io"
  ]
}
```

安装 binfmt_misc：

```bash
sudo apt-get update
sudo apt-get install -y qemu-user-static binfmt-support
```

查看支持的架构：

```bash
ls -al /proc/sys/fs/binfmt_misc
cat /proc/sys/fs/binfmt_misc/qemu-arm
```

创建 buildx 构建器：

```bash
docker buildx create --name multiarch-builder --use
docker buildx inspect --bootstrap
```

失败时删除后重建：

```bash
docker buildx rm <your-builder-name>
```

拉取 Ubuntu 22.04 镜像：

```bash
docker pull docker.m.daocloud.io/library/ubuntu:22.04
```

### 4.2 多阶段 Dockerfile 参考

> 说明：以下为 Linux Docker 整理版，已去掉 Windows MSVC 专用参数 `-A x64`、`/utf-8 /EHsc` 等。源码目录 `fastdds3.6.0` 需提前放在构建上下文。

```dockerfile
FROM ubuntu:22.04 AS builder

ENV DEBIAN_FRONTEND=noninteractive

RUN sed -i s@/archive.ubuntu.com/@/mirrors.aliyun.com/@g /etc/apt/sources.list \
  && apt-get clean \
  && apt-get update \
  && apt-get install -y --fix-missing --no-install-recommends \
    build-essential \
    cmake \
    libasio-dev \
    libssl-dev

RUN cmake --version

COPY fastdds3.6.0 /opt/

# 3. 编译 foonathan-memory
WORKDIR /opt/fastdds3.6.0/thirdparty/foonathan-memory/build
RUN cmake .. \
      -DFOONATHAN_MEMORY_BUILD_EXAMPLES=OFF \
      -DFOONATHAN_MEMORY_BUILD_TESTS=OFF \
      -DCMAKE_INSTALL_PREFIX=/opt/fastdds3.6.0/thirdparty/install \
      -DCMAKE_BUILD_TYPE=Release \
  && cmake --build . --target install --config Release

# 4. 编译 fastcdr
WORKDIR /opt/fastdds3.6.0/thirdparty/fastcdr/build
RUN cmake .. \
      -DCMAKE_INSTALL_PREFIX=/opt/fastdds3.6.0/thirdparty/install \
  && cmake --build . --target install --config Release

# 5. 编译 tinyxml2
WORKDIR /opt/fastdds3.6.0/thirdparty/tinyxml2/build
RUN cmake .. \
      -DCMAKE_INSTALL_PREFIX=/opt/fastdds3.6.0/thirdparty/install \
  && cmake --build . --target install --config Release

# 6. 编译 Fast DDS
WORKDIR /opt/fastdds3.6.0/build
RUN cmake .. \
      -DCMAKE_INSTALL_PREFIX=/opt/fastdds3.6.0/install \
      -DCMAKE_PREFIX_PATH="/opt/fastdds3.6.0/thirdparty/asio/asio;/opt/fastdds3.6.0/thirdparty/install" \
      -DNO_TLS=ON \
      -DCOMPILE_EXAMPLES=ON \
  && cmake --build . --target install --config Release

# 7. 编译 statistics-backend
WORKDIR /opt/fastdds3.6.0/thirdparty/statistics-backend/build
RUN cmake .. \
      -DCMAKE_INSTALL_PREFIX=/opt/fastdds3.6.0/thirdparty/install \
  && cmake --build . --target install --config Release

# 8. 复制 so 到 /usr/lib
WORKDIR /opt
RUN find /opt/fastdds3.6.0 -name "*.so*" -exec cp -P {} /usr/lib/ \;

CMD ["/bin/bash"]
```

如需启用 Security，在 Fast DDS 编译步骤加入：

```dockerfile
-DSECURITY=ON
-DOPENSSL_ROOT_DIR=/opt/openssl-4.0.1
```

### 4.3 构建镜像

单架构构建并加载到本地：

```bash
docker buildx build \
  --platform linux/amd64 \
  -t fastdds-multiarch:3.6.0-amd64 \
  --load .
```

```bash
docker buildx build \
  --platform linux/arm64 \
  -t fastdds-multiarch:3.6.0-arm64 \
  --load .
```

多架构构建：

```bash
docker buildx build --platform linux/amd64,linux/arm64 \
  -t fastdds-multiarch:3.6.0 \
  --load .
```

> 多平台同时构建时，`--load` 在部分 Docker 版本不支持；通常使用 `--push` 推送到镜像仓库，本地单架构调试使用 `--load`。

不使用缓存：

```bash
--no-cache
```

本地缓存示例：

```bash
docker buildx build --platform linux/amd64 -t fastdds:3.6.0-amd64 \
  --cache-to type=local,dest=./cache \
  --load .

docker buildx build --platform linux/arm64 -t fastdds:3.6.0-arm64 \
  --cache-from type=local,src=./cache \
  --cache-to type=local,dest=./cache \
  --load .
```

缩小缓存：

```bash
--cache-to type=local,dest=./cache-arm64,mode=min
```

清理：

```bash
docker system prune -a -f --volumes
docker builder prune -f -a
```

### 4.4 查看镜像架构

```bash
docker inspect [docker images name:tag] | grep -i 'architecture'
docker buildx imagetools inspect [docker images name:tag]
```

查看/清理 buildx 缓存：

```bash
docker buildx du
docker buildx du --verbose
docker buildx prune
docker buildx prune --all
docker buildx prune --filter "until=5m"
docker buildx prune --filter "until=24h" -f
docker buildx prune --keep-storage 5g -f
```

### 4.5 运行与测试

```bash
docker run -it --name fastdds-amd64 fastdds-multiarch:3.6.0-amd64
```

容器内验证：

```bash
fastdds --version
```

编译 hello_world 示例：

```bash
cmake .. -DCMAKE_PREFIX_PATH="/opt/fastdds3.6.0/install;/opt/fastdds3.6.0/thirdparty/install"
make
```

Debug 版本：

```bash
cmake .. -DCMAKE_BUILD_TYPE=Debug \
  -DLOG_NO_INFO=OFF \
  -DFASTDDS_ENABLE_INFO_LOG=ON \
  -DINTERNAL_DEBUG=ON \
  -DCMAKE_PREFIX_PATH="/opt/fastdds3.6.0/install;/opt/fastdds3.6.0/thirdparty/install"
cmake --build . --target install
```

Windows 示例：

```bash
cmake .. -DCMAKE_BUILD_TYPE=Debug ^
  -DLOG_NO_INFO=OFF ^
  -DFASTDDS_ENABLE_INFO_LOG=ON ^
  -DINTERNAL_DEBUG=ON ^
  -DCMAKE_PREFIX_PATH="D:\fastdds\Fast-DDS\install;D:\fastdds\Fast-DDS\thirdparty\install"
cmake --build . --target install
```

运行 publisher / subscriber：

```bash
goToExamples
cd hello_world/bin
./hello_world publisher
```

```bash
goToExamples
cd hello_world/bin
./hello_world subscriber
```

或使用 tmux：

```bash
tmux new-session "./hello_world publisher" \; \
     split-window "./hello_world subscriber" \; \
     select-layout even-vertical
```

宿主机与容器通信建议：

```bash
--network=host
```

从容器复制 so 到宿主机：

```bash
docker cp 容器id:文件路径 /usr/lib
```

---

## 5. Security、OpenSSL 与 SM3/SM4 改造

### 5.1 开启 Security 插件

编译 Fast DDS 时加入：

```bash
-DSECURITY=ON
```

### 5.2 OpenSSL 4.0.1 编译

Ubuntu 22.04：

```bash
apt install build-essential
apt install libc6-dev
apt install zlib1g-dev

./config --prefix=/usr/local/openssl4 \
         --openssldir=/etc/tmpssl4 \
         no-shared \
         zlib-dynamic \
         -Wno-error=implicit-function-declaration \
         -Wno-error=implicit-int

make -j4
make install
```

失败时：

```bash
make distclean
```

查看版本与算法：

```bash
openssl version
openssl version -a
openssl version -b
openssl version -d
openssl version -f

./openssl list -cipher-algorithms | grep -i sm4
./openssl list -digest-algorithms | grep -i sm3
./openssl ecparam -list_curves | grep -i SM2
```

Docker 中需设置环境变量：

```dockerfile
ENV PATH=/usr/local/openssl4/bin:$PATH
ENV LD_LIBRARY_PATH=/usr/local/openssl4/lib64:$LD_LIBRARY_PATH
```

容器内临时设置：

```bash
export PATH=/usr/local/openssl4/bin:$PATH
export LD_LIBRARY_PATH=/usr/local/openssl4/lib64:$LD_LIBRARY_PATH
source /etc/profile
```

### 5.3 生成 Security 证书

```bash
openssl ecparam -name prime256v1 > ecdsaparam

openssl req -nodes -x509 -days 3650 -newkey ec:ecdsaparam \
  -keyout maincakey.pem -out maincacert.pem -config maincaconf.cnf
```

Publisher/Subscriber 请求：

```bash
openssl req -nodes -new -newkey ec:ecdsaparam \
  -config partconf.cnf -keyout partkey.pem -out partreq.pem
```

目录下新建 `index.txt`，签发证书：

```bash
openssl ca -batch -create_serial -config maincaconf.cnf -days 3650 \
  -in partreq.pem -out partcert.pem
```

新建 `crlnumber`，内容写 `00`，生成 CRL：

```bash
openssl ca -gencrl -config maincaconf.cnf \
  -cert maincacert.pem -keyfile maincakey.pem -out crl.pem
```

拷贝 `examples\cpp\security\cert` 下的：

```text
governance_dds_sec.xml
permissions_dds_sec.xml
```

改名为：

```text
governance.xml
permissions.xml
```

签名：

```bash
openssl smime -sign -in governance.xml -text -out governance.smime \
  -signer maincacert.pem -inkey maincakey.pem

openssl smime -sign -in permissions.xml -text -out permissions.smime \
  -signer maincacert.pem -inkey maincakey.pem
```

为 Subscriber 生成证书时修改 `partconf.cnf` 的 `commonName`：

```bash
openssl req -nodes -new -newkey ec:ecdsaparam \
  -config partconf.cnf -keyout mainsubkey.pem -out partreq.pem

openssl ca -batch -create_serial -config maincaconf.cnf -days 3650 \
  -in partreq.pem -out mainsubcert.pem
```

注意：Fast DDS 验证证书的 subject name 顺序与 `permissions.xml` 可能不一致，需要把 Fast DDS 后台打印的 Subject name 复制到 `permissions.xml` 替换。例如：

```text
Subject name: emailAddress=example@eprosima.com,CN=Main Subscriber,O=eProsima,ST=MA,C=ES
```

### 5.4 SM4 改造方案

Fast DDS 通过升级 OpenSSL 到 3 以上版本支持 SM3/SM4，然后扩展：

```text
CryptoKeyFactory
CryptoKeyExchange
CryptoTransform
```

编译时使用 `-DSECURITY=ON` 激活加密插件。

改造重点：把 AES128 加密调整为 SM4-GCM，结合 XML 中 `dds.sec.crypto.keysize` 属性。

参考文件：

```text
src/cpp/security/cryptography/AESGCMGMAC_KeyFactory.cpp
src/cpp/security/cryptography/AESGCMGMAC_Transform.cpp
examples/cpp/security/xml备份/secure_publisher_profile.xml
```

#### AESGCMGMAC_Transform.cpp

约 1553 行 `serialize_SecureDataBody`：

```cpp
// 1. 获取 SM4-GCM 算法
const EVP_CIPHER *cipher = EVP_CIPHER_fetch(NULL, "SM4-GCM", NULL);
if (!cipher) {
    // 错误处理
}

// 2. 初始化加密上下文
if (!EVP_EncryptInit(e_ctx, cipher, session_key.data(), iv.data())) {
    // 错误处理
}

// 3. 可选：使用完毕后释放
// EVP_CIPHER_free(cipher);
```

约 1718 行 `serialize_SecureDataTag`：

```cpp
// 旧
int nBytes = use_256_bits ? 32 : 16;

// 新：SM4 固定 128 位
const int nBytes = 16;
RAND_bytes(key.master_salt.data(), nBytes);
RAND_bytes(key.master_sender_key.data(), nBytes);
```

约 1456 行 `AESGCMGMAC_Transform::compute_sessionkey` 及其调用：

```cpp
// 旧
bool use_256_bits = (key_mat.transformation_kind == c_transfrom_kind_aes256_gcm || ...);
int key_len = use_256_bits ? 32 : 16;

// 新：SM4 固定 128 位
int key_len = 16;
```

#### AESGCMGMAC_KeyFactory.cpp

约 950 行 `AESGCMGMAC_KeyFactory::create_key`：

- 移除 `use_256_bits` 参数，强制使用 16 字节。
- 函数内部所有 `nBytes` 赋值改为固定 16。
- 删除 `if (use_256_bits)` 分支。

同时关注：

```text
register_local_participant
register_local_datawriter
```

#### AESGCMGMAC_Types.h

约 55 行添加 SM4-GCM 类型定义：

```cpp
#define CRYPTO_TRANSFORMATION_KIND_SM4128_GCM       { {0, 0, 0, 5} }
```

#### AESGCMGMAC_KeyExchange.cpp

约 380 行 `KeyMaterialCDRSerialize`：

```cpp
auto kind = key.transformation_kind[3];
if (kind == 0) {
    // 空密钥材料
} else if (kind == 5) { // SM4-GCM
    uint8_t key_len = 16;
    // 序列化...
} else {
    // 保留原有 AES 分支或统一为 16
}
```

约 460 行 `KeyMaterialCDRDeserialize` 同上。

注意：所有 `DDS:Crypto:AES_GCM_GMAC` 标志改为：

```text
DDS:Crypto:SM4_GCM_GMAC
```

---

## 6. 常见问题与解决方案

### 6.1 Docker Security 验证数据收发正常，但控制台无 INFO 日志

原因：缺少 OpenSSL 4.0.1 的环境变量。

前提：C++ 代码中指定了 XML 路径。

解决：

```bash
export PATH=/usr/local/openssl4/bin:$PATH
export LD_LIBRARY_PATH=/usr/local/openssl4/lib64:$LD_LIBRARY_PATH
source /etc/profile
```

或在 Dockerfile 中：

```dockerfile
ENV PATH=/usr/local/openssl4/bin:$PATH
ENV LD_LIBRARY_PATH=/usr/local/openssl4/lib64:$LD_LIBRARY_PATH
```

测试：

```bash
openssl --version
```

结论：Windows 样例不需要指定 XML 位置，Ubuntu 中需要指定。

### 6.2 Docker 版本日志显示问题

检查 Fast DDS CMake 参数是否正确，尤其是日志开关与 Debug 构建。

### 6.3 host 模式 Wireshark 抓不到数据包

确认容器使用 `--network=host`，并检查网卡与 DDS 域配置。

### 6.4 Windows 下 `tid` / 日志异常

若出现 Jar 包加载问题导致日志中 TraceId 显示 `N/A`，建议在 Linux/Ubuntu 环境运行，或确认 Agent、Toolkit、依赖版本一致。

### 6.5 编译失败

删除 `build` 下的 `CMakeFiles`、`CMakeCache.txt` 后重新执行 CMake。

### 6.6 缺少 DLL

使用 Dependency Walker 检查依赖，常见缺失：

```text
Qt6Charts.dll
fastdds_statistics_backend-2.5.dll
Qt6Widgets.dll
Qt6Quick.dll
```

---

## 7. 其他协议与工具

### 7.1 Windows SOEM 编译（EtherCAT）

使用 SOEM 1.4.0，需要安装 Npcap（安装 Wireshark 时可能已安装）。

```bash
cmake .. -A x64 -DBUILD_SHARED_LIBS=ON \
  -DCMAKE_WINDOWS_EXPORT_ALL_SYMBOLS=ON \
  -DPCAP_ROOT_DIR="C:\Program Files\Npcap"
cmake --build . --config Release
```

IHMC EtherCAT Master Windows soemJava 编译：

```bash
cmake .. -A x64 \
  -DSOEM_ROOT_DIR="D:/fastdds/workspace/SOEM-1.4.0" \
  -DSOEM_LIBRARY_DIR="D:/fastdds/workspace/SOEM-1.4.0/build/Release" \
  -DCMAKE_WINDOWS_EXPORT_ALL_SYMBOLS=ON
cmake --build . --config Release
```

若报 `priMac`、`secMac` 问题：

```bat
findstr /s /n /c:"priMAC" *.c
```

用 Dependency Walker 检查 DLL 完整性。

SOEM 1.4.0 与 IHMC EtherCAT Master 0.16.0 可能 JNI 库不一致，需要：

```text
soem.dll
soemJava.dll
soemJava-win64
```

位置：

```text
D:\fastdds\workspace\SOEM-1.4.0\oshw\win32
```

`slaveinfo.exe` 位置：

```text
D:\fastdds\workspace\SOEM\build\samples\slaveinfo\Release
```

复制 `soem.dll` 到 `C:\Windows\System32`，管理员 CMD 运行：

```bat
slaveinfo.exe "\Device\NPF_{7204D7C8-475A-43D0-B421-245485C44806}"
```

查看网卡：

```powershell
slaveinfo.exe -l
```

或使用 Wireshark。

去掉 package 加载 DLL 限制：

```bat
findstr /s /n /c:"NativeLibraryLoader.loadLibrary" *.*
```

替换：

```text
src\main\java\us\ihmc\etherCAT\soemJavaNativeLibrary.java:36
```

并替换 jar 包中的 `soemJavaNativeLibrary.class`：

```bash
java -jar protocol-plugin-1.0-SNAPSHOT.jar "\Device\NPF_{7204D7C8-475A-43D0-B421-245485C44806}"
```

JNI 缺失时，将 `soemJava.dll` 拷贝到 `system32`。典型错误：

```text
java.lang.UnsatisfiedLinkError: 'long us.ihmc.soem.generated.soemJNI.ecx_slave(...)'
```

### 7.2 EthernetIP_Simulator 模拟器

安装 Python 3.10.11：

```bash
pip install cpppo
pip install -r requirements.txt
python main.py
```

或：

```bash
pip install --no-cache-dir -r requirements.txt
pip install -r requirements.txt -i https://pypi.tuna.tsinghua.edu.cn/simple
```

若提示 pip 不存在：

```bat
python -m ensurepip --upgrade
```

### 7.3 ProtoForge

> 三菱 MC 协议场景暂不能使用。

```bash
git clone https://github.com/suoten/ProtoForge.git
cd ProtoForge
```

前端需要 Node.js 18+：

```bash
cd web && npm install && npm run build
```

后端：

```bash
cd ProtoForge
# 修改 site.py 中 locale 为 utf-8
pip install -e .
protoforge demo
```

Docker：

```bash
docker compose up -d
# 浏览器访问 http://localhost:8000
# 默认账号：admin / admin
docker-compose down
```

本地构建：

```bash
docker build -t protoforge:local .
docker run -d --name protoforge -p 8000:8000 protoforge:local
```

或：

```bash
docker run -d --name protoforge --network=host -p 8000:8000 \
  -e PROTOFORGE_ADMIN_PASSWORD=admin protoforge:local
docker logs -f protoforge
```

### 7.4 openpowerlink 动态库

```bash
git clone https://git.code.sf.net/p/openpowerlink/code openpowerlink-code
cd openpowerlink-code
mkdir build && cd build

cmake .. -A x64 -DCMAKE_BUILD_TYPE=Release \
  -DOPLK_BUILD_STACK=ON \
  -DOPLK_BUILD_APPS=OFF \
  -DOPLK_TARGET_PLATFORM=windows \
  -DOPLK_NETIF=winpcap \
  -DOPLK_BUILD_SHARED_LIB=ON \
  -DOPLK_BUILD_STATIC_LIB=OFF \
  -DOPLK_MN_MODE=ON

cmake --build . --target install
```

Linux：

```bash
cmake .. -DCMAKE_BUILD_TYPE=Release \
  -DOPLK_BUILD_STACK=ON \
  -DOPLK_BUILD_APPS=OFF \
  -DOPLK_TARGET_PLATFORM=linux \
  -DOPLK_NETIF=linux \
  -DOPLK_BUILD_STATIC_LIB=OFF \
  -DOPLK_BUILD_SHARED_LIB=ON \
  -DOPLK_MN_MODE=ON

make -j4
cmake --build . --target install
```

### 7.5 CoSeMa 动态库

```bash
make shared
```

---

## 8. 参考链接汇总

- Fast DDS Releases：<https://github.com/eProsima/Fast-DDS/releases>
- Fast DDS 文档：<https://fast-dds.docs.eprosima.com/_/downloads/en/v3.6.0/pdf/>
- Fast-DDS-Gen：<https://github.com/eProsima/Fast-DDS-Gen>
- Fast DDS Statistics Backend：<https://github.com/eProsima/Fast-DDS-statistics-backend>
- Fast DDS Monitor：<https://github.com/eProsima/Fast-DDS-monitor>
- OpenSSL SM4 文档：<https://docs.openssl.org/4.0/man7/EVP_CIPHER-SM4/>
- SOEM：<https://github.com/OpenEtherCATsociety/SOEM>
- ProtoForge：<https://github.com/suoten/ProtoForge>