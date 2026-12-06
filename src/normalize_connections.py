"""Aggregate the official v783 no-threshold export by directed root pair."""
from pathlib import Path
import sys

import pyarrow as pa
import pyarrow.csv as csv
import pyarrow.feather as feather

source, output = map(Path, sys.argv[1:])
columns = {"pre_root_id": pa.int64(), "post_root_id": pa.int64(), "syn_count": pa.int32()}
with pa.input_stream(str(source), compression="gzip") as stream:
    table = csv.read_csv(stream, convert_options=csv.ConvertOptions(
        include_columns=list(columns), column_types=columns))
if table.num_rows < 16_000_000 or any(col.null_count for col in table.columns):
    raise ValueError("Incomplete FlyWire export")
pairs = table.group_by(["pre_root_id", "post_root_id"]).aggregate([("syn_count", "sum")])
if pairs.num_rows < 16_000_000:
    raise ValueError("Incomplete set of FlyWire pairs")
pairs = pairs.rename_columns(["pre_pt_root_id", "post_pt_root_id", "syn_count"])
temporary = output.with_suffix(".part")
feather.write_feather(pairs, temporary, compression="lz4")
temporary.replace(output)
print(f"Full export: {table.num_rows:,} neuropil rows, {pairs.num_rows:,} directed pairs")
