"""Generate a synthetic Qianji export; never reads a user's ledger."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(root / 'server/tests/data_tools'))
from test_qianji_export import content, record

rows = [record(f'synthetic-{i}', 分类='餐饮' if i % 2 else '交通') for i in range(1, 102)]
rows += [record(f'refund-{i}', 分类='餐饮' if i % 2 else '交通', 类型='退款', 金额='1.00', 关联账单=f'synthetic-{i}') for i in range(1, 4)]
rows += [record('income-1', 分类='奖金', 类型='收入')]
output = root / 'outputs/validation/humanized-import-20261115'
output.mkdir(parents=True, exist_ok=True)
(output / 'QianJi_synthetic_105.xlsx').write_bytes(content(rows, false_dimension=True))
