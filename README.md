# ML Shipment Create

自动化创建 Mercado Libre Full 入仓货件。授权复用旁边 `ML_get_reports` 项目的 DGYZ / MS 配置和 token。

## 本地网页

启动网页：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\server.ps1 -Port 8790
```

或双击：

```text
start_web.bat
```

打开：

```text
http://127.0.0.1:8790/
```

网页支持上传发货 Excel、展示有效列、按站点识别 DGYZ/MS、调用美客多接口匹配 SKU 的候选 Listing 和 ML code、展示包装属性和小中大超大件形态、按货件名称分组、导出新表格，并提交创建货件。

## 目录约定

默认会从以下位置读取授权文件：

```text
D:\OneDrive\文档\ML_get_reports
```

店铺映射：

| Store | Config | Token |
| --- | --- | --- |
| `dgyz` | `mercado_app_config_DGYZ.json` | `mercado_tokens.json` |
| `ms` | `mercado_app_config_ms.json` | `mercado_tokens_ms.json` |

## 准备货件明细

复制模板：

```powershell
Copy-Item .\examples\shipment_items.template.csv .\shipment_items.csv
```

CSV 字段：

```csv
user_product_id,quantity
MLMU123456789,12
```

`user_product_id` 是 Mercado Libre 的 User Product ID，不是普通 listing id。数量必须是正整数。
单次创建最多 200 个不同的 `user_product_id`，同一个 `user_product_id` 不能重复。

## 创建货件

先 dry-run 检查请求体：

```powershell
powershell -ExecutionPolicy Bypass -File .\create_full_inbound.ps1 -Store dgyz -InputCsv .\shipment_items.csv -DryRun
```

正式创建：

```powershell
powershell -ExecutionPolicy Bypass -File .\create_full_inbound.ps1 -Store dgyz -InputCsv .\shipment_items.csv
```

MS 店铺：

```powershell
powershell -ExecutionPolicy Bypass -File .\create_full_inbound.ps1 -Store ms -InputCsv .\shipment_items.csv
```

脚本会：

1. 读取对应店铺 token。
2. token 快过期时自动 refresh。
3. POST 创建入仓货件。
4. 轮询 creation process。
5. 输出 `inbound_id`、状态和 Mercado Libre 后台排期链接。
6. 把请求和结果保存到 `outputs` 目录。

## 常用参数

```powershell
-Store dgyz|ms
-InputCsv .\shipment_items.csv
-MaxWaitSeconds 180
-PollSeconds 5
-DryRun
```

如果 `ML_get_reports` 不在默认位置：

```powershell
powershell -ExecutionPolicy Bypass -File .\create_full_inbound.ps1 -Store dgyz -InputCsv .\shipment_items.csv -ReportsRoot "D:\path\to\ML_get_reports"
```

## 注意

创建成功后，Mercado Libre 通常还需要在返回链接里继续完成排期、装箱/标签等后续动作。这个脚本负责创建入仓流程并拿到平台返回的后续操作入口。

