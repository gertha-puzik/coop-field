using System;
using System.Collections.Generic;
using System.Globalization;
using Newtonsoft.Json.Linq;

namespace Elysia.UnityTrial
{
    public sealed class WorldMap
    {
        public readonly int Columns;
        public readonly int Rows;
        public readonly string Paint;
        private readonly bool[,] zones;
        private readonly float[,] heights;
        private readonly Dictionary<(int x, int y), List<HeightRect>> rectangles =
            new Dictionary<(int x, int y), List<HeightRect>>();

        public WorldMap(JObject data)
        {
            Columns = data.Value<int>("cols");
            Rows = data.Value<int>("rows");
            if (Columns < 1 || Columns > 60 || Rows < 1 || Rows > 40)
                throw new ArgumentException("Размер карты не поддерживается.");
            Paint = data.Value<string>("paint");
            zones = new bool[Columns, Rows];
            heights = new float[Columns, Rows];
            if (data["zones"] is JArray area)
                foreach (var zone in area)
                    for (var y = Math.Max(0, zone.Value<int>("r0")); y <= Math.Min(Rows - 1, zone.Value<int>("r1")); y++)
                        for (var x = Math.Max(0, zone.Value<int>("c0")); x <= Math.Min(Columns - 1, zone.Value<int>("c1")); x++)
                            zones[x, y] = true;

            if (data["objects"] is JArray objects)
                foreach (var item in objects)
                {
                    var x = item.Value<int>("c");
                    var y = item.Value<int>("r");
                    var kind = item.Value<string>("kind");
                    if (InBounds(x, y) && (kind == "ground" || kind == "entry" || kind == "battle" || kind == "path"))
                        zones[x, y] = true;
                }

            if (data["elev"] is JObject elevation)
                foreach (var row in elevation.Properties())
                {
                    var parts = row.Name.Split(',');
                    if (parts.Length != 2 && parts.Length != 4)
                        continue;
                    var coords = new float[parts.Length];
                    var valid = true;
                    for (var i = 0; i < parts.Length; i++)
                        valid &= float.TryParse(parts[i], NumberStyles.Float, CultureInfo.InvariantCulture, out coords[i]) &&
                                 !float.IsNaN(coords[i]) && !float.IsInfinity(coords[i]);
                    if (!valid || !InBounds((int)Math.Floor(coords[0]), (int)Math.Floor(coords[1])))
                        continue;
                    var level = Math.Max(0, Math.Min(20, row.Value.Value<float>()));
                    if (coords.Length == 2)
                        heights[(int)coords[0], (int)coords[1]] = level;
                    else if (coords[2] > 0 && coords[3] > 0)
                        Index(new HeightRect(coords[0], coords[1],
                            Math.Min(coords[0] + coords[2], Columns), Math.Min(coords[1] + coords[3], Rows), level));
                }
        }

        public bool InBounds(int x, int y) => x >= 0 && x < Columns && y >= 0 && y < Rows;
        public bool IsZone(int x, int y) => InBounds(x, y) && zones[x, y];

        public float Height(float x, float y)
        {
            var cell = ((int)Math.Floor(x), (int)Math.Floor(y));
            if (!InBounds(cell.Item1, cell.Item2))
                return 0;
            if (rectangles.TryGetValue(cell, out var list))
                for (var i = list.Count - 1; i >= 0; i--)
                {
                    var box = list[i];
                    if (x >= box.X && x < box.Right && y >= box.Y && y < box.Bottom)
                        return box.Level * 0.32f;
                }
            return heights[cell.Item1, cell.Item2] * 0.32f;
        }

        public void Boundaries(int x, int y, SortedSet<float> xs, SortedSet<float> ys)
        {
            xs.Clear();
            ys.Clear();
            xs.Add(x); xs.Add(x + 1);
            ys.Add(y); ys.Add(y + 1);
            // Neighboring rectangles can split a cliff edge along the shared cell boundary.
            for (var cy = y - 1; cy <= y + 1; cy++)
                for (var cx = x - 1; cx <= x + 1; cx++)
                    if (rectangles.TryGetValue((cx, cy), out var list))
                        foreach (var box in list)
                        {
                            if (box.X > x && box.X < x + 1) xs.Add(box.X);
                            if (box.Right > x && box.Right < x + 1) xs.Add(box.Right);
                            if (box.Y > y && box.Y < y + 1) ys.Add(box.Y);
                            if (box.Bottom > y && box.Bottom < y + 1) ys.Add(box.Bottom);
                        }
        }

        private void Index(HeightRect box)
        {
            for (var y = (int)Math.Floor(box.Y); y < Math.Ceiling(box.Bottom); y++)
                for (var x = (int)Math.Floor(box.X); x < Math.Ceiling(box.Right); x++)
                {
                    if (!rectangles.TryGetValue((x, y), out var list))
                        rectangles[(x, y)] = list = new List<HeightRect>();
                    list.Add(box);
                }
        }

        private readonly struct HeightRect
        {
            public readonly float X, Y, Right, Bottom, Level;
            public HeightRect(float x, float y, float right, float bottom, float level)
            {
                X = x; Y = y; Right = right; Bottom = bottom; Level = level;
            }
        }
    }
}
