"""Expose documented hemibrain aliases when the exact v783 annotation has no cell_type."""
import sys

import pandas as pd

source, destination = sys.argv[1:]
table = pd.read_csv(source, sep="\t", dtype=str, keep_default_na=False, low_memory=False)
mask = table["cell_type"].eq("") & table["hemibrain_type"].isin(["LPLC2", "DNa02"])
table.loc[mask, "cell_type"] = table.loc[mask, "hemibrain_type"]
table.to_csv(destination, sep="\t", index=False)
print(f"Added {int(mask.sum())} published type aliases to the FlySim tags")
