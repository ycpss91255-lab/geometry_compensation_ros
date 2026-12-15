# ros_node-rs

Rust ROS 2 node 的 repo 範本：純 Rust 核心 crate＋ROS 2 Humble 外層 crate（rclrs 0.8，Rust 1.85）。附一個範例 node `ros_node`，以及其他 repo 可以直接 `FROM` 的共用映像。

node 的外部行為（命名、參數、QoS、log、錯誤處理、就緒檢查、目錄結構）規定在 [doc/node-spec.md](doc/node-spec.md)，本文件只說明怎麼使用這個 repo。

## 目錄結構

```text
core/      純 Rust 核心（crate node_core），只用 log crate，不依賴 ROS
ros/       ROS 外層（crate＋ROS 套件 node_ros，ament_cargo）
           src/main.rs        範例 node ros_node
           src/bin/node_ready.rs  就緒檢查指令
           share/config/      要安裝的參數檔 symlink
config/    參數檔 config/<node>.param.yaml（子目錄是 base 的 component）
schema/    參數檔的 JSON Schema
launch/    launch 檔
script/    just 指令的實作、lint 工具
test/      bats 測試、shell 測試、fixture
doc/       doc/node-spec.md 等文件
```

`node_ros` 提供給 node 使用的模組：`topics`（topic 名稱參數）、`qos`（QoS 參數）、`params`（讓 `-p` 優先於參數檔）、`logging`（`log` 轉送到 ROS logging）、`ready`（就緒檔）、`shutdown`（SIGINT／SIGTERM 正常結束），用法見「核心與 node_ros 模組」。

## 開發

所有建置與測試都在 Docker 裡跑，host 只需要 Docker 和 just。

| 指令 | 內容 |
|---|---|
| `just build` | 建 devel 映像，在容器裡 `cargo build`（輸出在 `target/`） |
| `just test` | 建 devel-test 映像，跑 `test/bats/` 的 unit、repo、image 三組測試，含 `cargo test --workspace` |
| `just lint` | 在 devel 映像裡跑 `cargo fmt --check` 和 `cargo clippy`（警告視為錯誤） |
| `just docker run` | 進入 devel 容器的互動 shell |

本機映像名稱是 `<user>/ros_node-rs:devel`（`<user>` 是 `.env.generated` 的 `DOCKER_HUB_USER`）。devel 容器的使用者和 host 帳號相同，`.env.generated` 的 `WS_PATH` 掛載在容器的 `~/work`。

CI（`.github/workflows/main.yaml`）的 `gate` 跑 `just test`。

## 執行

在 devel 容器裡（`just docker run`）用 colcon 建置，建在 repo 外面的 workspace，不會在 repo 裡留下 `build/`、`install/`：

```sh
source /opt/ros/humble/setup.bash
mkdir -p ~/node_ws && cd ~/node_ws
colcon build --base-paths ~/work/<repo 在 WS_PATH 下的路徑> --packages-up-to node_ros
source install/setup.bash

ros2 launch node_ros ros_node.launch.xml
ros2 launch node_ros ros_node.launch.xml deploy_param_file:=/path/to/deploy.param.yaml
ros2 run node_ros ros_node --ros-args \
  --params-file install/node_ros/share/node_ros/config/ros_node.param.yaml \
  -p processing.prefix:=X
```

- 範例 node 訂閱 `~/input/in`、發布 `~/output/out`（std_msgs/String），輸出是 `processing.prefix` 加上輸入。
- 參數分層：repo 參數檔 < 部署參數檔（launch 參數 `deploy_param_file`）< `-p`。所有參數都必須有值，程式內沒有預設值，缺少或不合法時 node 以非 0 結束並寫出參數名稱。
- topic 名稱由 `topics.input.<port>`、`topics.output.<port>` 決定，QoS 由 `qos.<input|output>.<port>.{reliability,durability,history,depth}` 決定，預設值都在 `config/ros_node.param.yaml`。
- 就緒檢查：`node_ready <node 完整名稱>` 在 node 初始化完成後回傳 0（例：`ros2 run node_ros node_ready /ros_node`）。規則見 [doc/node-spec.md「就緒與健康檢查」](doc/node-spec.md#就緒與健康檢查)。

給 base 的 Docker healthcheck 用時（欄位依 base#1940，該 issue 尚未完成）：`node_ready` 執行時需要 ROS 的 shared library，所以要先 source ROS 環境：

```toml
[services.seggpt_rs.healthcheck]
test = ["CMD", "bash", "-c", "source /opt/ros/humble/setup.bash && <install>/lib/node_ros/node_ready /vision/seggpt_rs"]
interval = "5s"
timeout = "2s"
retries = 3
start_period = "30s"
```

`<install>` 換成容器裡 colcon install 目錄下的 `node_ros`。

## runtime 映像

`builder` 用 release 模式編譯節點。`runtime` 從 `ros:humble-ros-core` 建置，啟動時依序載入原始碼編譯的介面套件（`/opt/interfaces/install`）和節點（`/opt/app/install`）。可直接執行 `docker run --rm <image> ros2 launch node_ros ros_node.launch.xml`。

`BASE_IMAGE` 和 `RUNTIME_IMAGE` 必須使用同一個 ROS 版本。切換版本時，請在 `setup.toml` 同步更新兩者。CI 的映像測試會將所有 `[[build.args]]` 傳給 Docker。

`runtime-test` 會用 `ros2 run` 和 `ros2 launch` 驗證節點就緒，逐一檢查 `ros-env` 編入的介面套件是否有 C typesupport 函式庫，並用 `ldd` 檢查 `lib/node_ros/` 下每個 ELF 執行檔。缺少函式庫、符號版本或找不到 ELF 執行檔時，建置會失敗。

## 核心與 node_ros 模組

`node_core` 是純 Rust 核心，不能依賴 rclrs 或任何 ROS crate，所以不需要 ROS 環境就能建置和測試。核心只透過 `log` crate 回報，由 ROS 層轉送到 ROS logging；核心看不到參數，參數由 ROS 層讀出後交給它。範例處理 `Prefixer::process` 回傳 `prefix + input`（prefix 來自參數 `processing.prefix`），輸入為空時照樣處理，並寫一筆 warn。

`node_ros` 是包在 `node_core` 外面的 ROS 2 層（rclrs），建置時需要已 source 的 ROS 環境（`ROS_DISTRO`、`AMENT_PREFIX_PATH`）。它 re-export `node_core` 與 `rclrs`，並提供下列模組；`ros/src/main.rs` 的範例 node 用到了全部模組。

### topics

`topics::input(&node, port)`、`topics::output(&node, port)` 讀必填參數 `topics.<input|output>.<port>` 作為 port 的 topic 名稱，預設值（`~/input/<port>`、`~/output/<port>`）只放在 repo 參數檔。值原樣交給 rcl，由 rcl 展開 `~`；remap 規則 `-r ~/input/<port>:=…` 只在參數維持預設值時才對得上，所以不需要合併邏輯，`-p` 自然優先於 `-r`。參數宣告不了（參數檔和命令列都沒有值）時回傳 `TopicError`，`param()` 是完整參數名稱，例如 `topics.input.in`。

### qos

`qos::input(&node, port)`、`qos::output(&node, port)` 讀必填參數 `qos.<input|output>.<port>.{reliability,durability,history,depth}`，預設值同樣只放在 repo 參數檔。缺值、型別錯或值不合法時回傳 `QosError`，`param()` 是完整參數名稱，例如 `qos.output.out.reliability`。用 `PortQos::profile()` 建立 publisher 或 subscription。

`Topic` 與 `PortQos` 持有它們宣告的參數：rclrs 在參數的 handle 被 drop 時會取消宣告，所以 node 使用期間（直到 spin 結束）都要保留它們。

### params

參數分層是 repo 參數檔 < 部署參數檔 < 啟動時的 `-p`。只靠 rcl 給不出這個順序：有兩個 `--params-file` 時，後面檔案的值會蓋過命令列的 `-p`。所以 `params::cli_param_args(args)` 取出命令列 `--ros-args` 區段裡的 `-p`／`--param` 規則（區段到 `--` 或結尾為止，可以有好幾段），包成 `--ros-args -p <rule>…`（沒有規則時為空），當作 node 專屬參數（rclrs `NodeOptions::arguments`）再交給 node 一次；node 專屬參數的優先順序高於所有全域參數，包括參數檔。規則原樣轉交，rcl 照原本的方式解析，值的型別不變。`params::cli_param_rules(args)` 只回傳規則本身。

```rust
let node = executor.create_node(
    "my_node".arguments(node_ros::params::cli_param_args(std::env::args())),
)?;
```

帶 node 名稱前綴的規則（`-p <node>:<name>:=<value>`）也會原樣轉交，但對 node 不會生效：rclrs 0.8 只套用存在 `/**` 或 node 完整名稱底下的 `-p` 規則，而 rcl 不接受前綴裡有 `/`。

### logging

`logging::install(&node)` 把 node 的 ROS logger 設成整個 process 的 `log` logger，讓核心的 `log` 紀錄進到 rosout。node 建立後立刻呼叫一次；已經裝過 `log` logger（包括之前呼叫過）就會失敗，所以每個 process 只呼叫一次。同一個 process 有多個 node 時，所有紀錄都送到第一個傳入的 node。

```rust
node_ros::logging::install(&node)?;
```

- 等級對應：trace／debug → DEBUG、info → INFO、warn → WARN、error → ERROR。`log` 這邊全部放行，印不印由 ROS logger 的等級（`--log-level`）決定。
- 每筆紀錄都用 node 的 logger 名稱、從這個模組裡的同一個呼叫點送出，所以 ROS log 的檔案、行號、函式指向 `node_ros::logging`，不是產生紀錄的 `log::warn!`。
- 重複的紀錄依呼叫點（紀錄的 `file:line`，沒有位置時用 target）節流：每個呼叫點每秒（`THROTTLE_PERIOD`）最多轉送一筆，不分等級，其餘丟掉；視窗從上一筆被轉送的紀錄起算，各呼叫點分開計算。rclrs 本身的節流以呼叫點為 key，在這裡只看得到轉送器那一個呼叫點，所以不能用。節流判斷是 `Throttle`（`Throttle::new(period)`、`allow(file, line, now)`，時鐘由呼叫端傳入，方便測試）。

### ready

node 自己回報就緒：啟動時刪掉舊的就緒檔（容器重啟留下的不能算就緒），初始化（參數、endpoint、核心）完成後寫入就緒檔，正常結束時刪除。檢查指令 `node_ready` 只讀這份本機狀態（`ready::is_ready`）。

```rust
let mut readiness = node_ros::ready::Readiness::begin(&node)?;
let topic = node_ros::topics::input(&node, "in")?;
readiness.ready()?;
executor.spin(SpinOptions::default()).first_error()?;
readiness.finish()?;
```

- 就緒檔是 `<dir>/<name>`：`<dir>` 是環境變數 `ROS_NODE_READY_DIR`（`DIR_ENV`），未設定或為空時用 `/tmp/ros_node_ready`（`DEFAULT_DIR`）；`<name>` 是 node 完整名稱去掉開頭的 `/`，其餘 `/` 換成 `.`（`/t/ros_node` → `t.ros_node`）。這是執行期的慣例，不是 ROS 參數。
- 內容是 `<pid> <starttime>`，starttime 是 `/proc/<pid>/stat` 的第 22 欄；PID 存活且 starttime 相符才算就緒，PID 被別的 process 重用時不會誤判。其他內容（例如舊的只有 PID 的格式）都不算就緒。
- `Readiness::begin` 在 node 建立後立刻呼叫；`Readiness::at(path)` 用指定的路徑。`ready()` 寫入本 process 的 PID 與 starttime（必要時建立目錄），先寫到旁邊再 rename，檔案一出現就是完整的。`finish()` 刪除就緒檔；drop 時也會刪，但忽略錯誤。

### shutdown

在第一次 `spin` 前呼叫一次 `shutdown::halt_on_signals(executor.commands().clone())`。每次收到 SIGINT 或 SIGTERM，executor 都會排入停止工作，讓 `spin` 正常回傳，節點就能清除就緒檔。在首次 `spin` 前或兩次 `spin` 之間收到的訊號會在下一次 `spin` 處理。

### node_ready

`node_ready <node 完整名稱>`：node 的就緒檔記錄的是存活且 starttime 相符的 process 時回傳 0，否則回傳 1；用法錯誤（`-h`／`--help`、沒有或多於一個參數、名稱為空）回傳 2。只讀本機狀態，不查詢 ROS graph，速度足以當 Docker healthcheck。

## 從範本建立 node repo

1. 在 GitHub 上按 **Use this template** 建立新 repo，clone 下來後先跑 `just test`，確認全部通過。
2. 改 repo 名稱：`setup.toml` 的 `[[image.rules]] rule = "string:ros_node-rs"`，以及 `.github/workflows/main.yaml` 裡的 `image_name`、`archive_name_prefix`。`publish-rust-base` job 發布的是共用映像，node repo 不需要。
3. 套件名稱在整個系統裡不能重複：把核心 crate `node_core` 改名為 `<module>_core`、ROS 套件（也是 crate）`node_ros` 改名為 `<module>_ros`。要改的檔案：
   - `Cargo.toml`：`[workspace.dependencies]` 的 `node_core`。
   - `core/Cargo.toml`：`[package] name`。
   - `ros/Cargo.toml`：`[package] name`、對 `node_core` 的依賴。
   - `ros/package.xml`：`<name>`。
   - `ros/src`（`main.rs`、`lib.rs`、`bin/node_ready.rs`）、`core/tests`、`ros/tests` 裡的 `use node_core::…`／`use node_ros::…` 與 `node_ros::…` 路徑。
   - `launch/ros_node.launch.xml`：`find-pkg-share` 與 `<node pkg=…>`。
   - `test/package_names.sh`：`PKG=<module>_ros`、`CORE=<module>_core`（測試只從這裡取套件名稱）。
   - `test/fixtures/topic_probe` 不用改：它的 `Cargo.toml` 寫 `@PKG@`，測試建置時換成 `PKG`。
   - `Cargo.lock`：改完後在 devel 容器裡跑 `cargo update --workspace` 重新產生（`just build`、`just test`、`just lint` 都用 `--locked`，lock 裡還是舊名稱會失敗）。
   - 文件裡的指令範例（本 README 的 `ros2 run node_ros …` 與「核心與 node_ros 模組」的程式範例、`doc/node-spec.md` 等）一併更新。
   - 最後在 devel 容器裡跑 `cargo fmt --all`：名稱變了，rustfmt 要的 `use` 排序可能跟著變（例如 `use <module>_core` 排到 `use log` 前面），不跑的話 `just lint` 會失敗。
4. 把範例 node `ros_node` 改成你的 node 名稱 `<node>`：
   - `ros/Cargo.toml` 的 `[[bin]] name`，`ros/src/main.rs` 的 `NODE_NAME`。
   - `config/ros_node.param.yaml`、`schema/ros_node.schema.json`、`launch/ros_node.launch.xml` 改名為 `<node>.*`，並更新 launch 檔裡的 `exec`、`name` 和參數檔路徑。
   - `ros/share/config/` 底下每個參數檔要有一個同名的 symlink（cargo ament-build 只安裝這裡的檔案）：
     ```sh
     ln -s ../../../config/<node>.param.yaml ros/share/config/<node>.param.yaml
     ```
     舊的 `ros/share/config/ros_node.param.yaml` 要刪掉。
5. 把 `core/` 的範例處理（`Prefixer`）換成你的核心邏輯，參數和 port 照 [doc/node-spec.md](doc/node-spec.md) 加進參數檔與 schema。
6. `test/` 裡的測試是針對範例 node 和 repo 名稱寫的：照 TDD 先把測試改成新的名稱和行為，再改程式，最後 `just test`、`just lint` 都要通過。

## 共用映像

CI 在 main 上發布 `ghcr.io/ycpss91255-lab/ros_node-rs:main-rust-base`（linux/amd64＋linux/arm64）；打 tag 時發布 `ghcr.io/ycpss91255-lab/ros_node-rs:<tag>-rust-base`，沒有 `latest`。

內容：ROS 2 Humble（ros:humble-ros-base）、Rust 1.85（含 rustfmt、clippy）、rosidl_generator_rs、colcon-cargo、colcon-ros-cargo、cargo-ament-build，以及建置介面套件的 `interfaces-build`（見「介面套件」）。

- 自己的 Dockerfile `FROM` 它時，把 build context 裡的 `interfaces.repos`、`interfaces.packages` 複製進去再執行 `interfaces-build`，之後 source `/opt/interfaces/install/setup.bash`：
  ```dockerfile
  COPY interfaces.repos interfaces.packages /opt/interfaces/
  RUN interfaces-build /opt/interfaces/interfaces.repos \
          /opt/interfaces/interfaces.packages /opt/interfaces && \
      rm -rf /opt/interfaces/build /opt/interfaces/log
  ```

- 沒有 user 層，以 root 執行；`ENTRYPOINT []`，不會自動載入 ROS 環境，要自己 `source /opt/ros/humble/setup.bash`：
  ```sh
  docker run --rm ghcr.io/ycpss91255-lab/ros_node-rs:main-rust-base \
    bash -c 'source /opt/ros/humble/setup.bash && cargo --version'
  ```
- 用 base 範本的 repo 把它設成 `BASE_IMAGE` 時，要避開 base#2590（apt mirror 被重複替換）：在 `setup.toml` 的 `[[build.args]]` 和 CI 的 `build_args` 都設 `APT_MIRROR_UBUNTU=archive.ubuntu.com`。
  ```toml
  [[build.args]]
  key = "APT_MIRROR_UBUNTU"
  value = "archive.ubuntu.com"
  ```
  ```yaml
  build_args: |
    BASE_IMAGE=ghcr.io/ycpss91255-lab/ros_node-rs:main-rust-base
    APT_MIRROR_UBUNTU=archive.ubuntu.com
  ```

## 介面套件

自訂訊息（例如 `vision_interfaces`）用固定 tag 的原始碼，在映像建置時建好；映像裡的 rosidl_generator_rs 會產生 Rust 型別。要用哪些介面套件寫在 Dockerfile 旁的兩個檔案：單一 node 的 repo 放在 repo 根目錄，pool repo 放在各 module 的 `modules/<name>/`。

- `interfaces.repos`：vcstool 格式，每個 repo 的 `version` 必須是遠端的 tag，寫 branch 或 commit 會讓建置失敗。
- `interfaces.packages`：要建置的套件，一行一個，`#` 開頭是註解。只會建置列出的套件和它們的依賴（一個 repo 可能不只有 msgs 套件）；`interfaces.repos` 有內容時至少要列一個。

```yaml
# interfaces.repos
repositories:
  vision_interfaces:
    type: git
    url: https://github.com/ycpss91255-lab/vision_interfaces.git
    version: v0.1.0
  pipeline_scheduler:
    type: git
    url: https://github.com/ycpss91255-lab/pipeline_scheduler.git
    version: v0.1.1
```

```text
# interfaces.packages
vision_interfaces
pipeline_scheduler_msgs
```

範本附的兩個檔案只有註解範例，空的也能建置。`just build` 時映像裡的 `interfaces-build`（rust-base 內建）會 `vcs import` 再 `colcon build --packages-up-to` 到 `/opt/interfaces/install`；devel、devel-test 與測試都會 source 它。

使用的套件在 `package.xml` 加上 `<depend>vision_interfaces</depend>`，Cargo 依賴 `ros-env = "0.3"`，程式裡：

```rust
use ros_env::vision_interfaces;
```

## QoS 注意事項

- repo 參數檔的預設是處理階段之間用的 reliable、volatile、keep_last、depth 10。
- 直接訂閱感測器資料的 port 要照規範用 `SensorDataQoS`（best_effort、volatile、keep_last、depth 5）：在參數檔設定該 port 的 `qos.input.<port>.*`。reliable 的 subscriber 收不到 best effort publisher 的資料。
- 兩端 QoS 不相容時 ROS 不會報錯，只是收不到訊息；可以用 `ros2 topic info -v <topic>` 查看兩端實際的 QoS。
