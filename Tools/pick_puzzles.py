#!/usr/bin/env python3
"""Picks about 50,000 well-tested puzzles from the Lichess puzzle database (CC0), spread evenly
across ratings. Reads the CSV on stdin and writes App/Resources/puzzles.csv."""
import csv, heapq, math, sys

PER_BUCKET = 2000          # 26 buckets of 100 rating points, 400 to 3000
buckets = {}
reader = csv.reader(sys.stdin)
header = next(reader)
col = {name: i for i, name in enumerate(header)}
seen = 0
for row in reader:
    seen += 1
    try:
        rating = int(row[col["Rating"]]); rd = int(row[col["RatingDeviation"]])
        pop = int(row[col["Popularity"]]); plays = int(row[col["NbPlays"]])
    except ValueError:
        continue
    if rd > 85 or pop < 85 or plays < 300 or not (400 <= rating < 3000):
        continue
    moves = row[col["Moves"]].split()
    if len(moves) < 2 or len(moves) > 12:
        continue
    score = pop + 4 * math.log(plays)
    b = rating // 100
    heap = buckets.setdefault(b, [])
    item = (score, row[col["PuzzleId"]], row[col["FEN"]], row[col["Moves"]], rating, row[col["Themes"]])
    if len(heap) < PER_BUCKET:
        heapq.heappush(heap, item)
    elif score > heap[0][0]:
        heapq.heapreplace(heap, item)

out = [x for h in buckets.values() for x in h]
out.sort(key=lambda x: x[4])
with open("App/Resources/puzzles.csv", "w", newline="") as f:
    w = csv.writer(f, lineterminator="\n")
    for score, pid, fen, moves, rating, themes in out:
        w.writerow([pid, fen, moves, rating, themes])
print(f"read {seen} puzzles, kept {len(out)}", file=sys.stderr)
