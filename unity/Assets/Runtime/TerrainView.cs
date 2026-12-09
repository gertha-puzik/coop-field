using System;
using System.Collections.Generic;
using System.Linq;
using UnityEngine;
using UnityEngine.Rendering;

namespace Elysia.UnityTrial
{
    public sealed class TerrainView : IDisposable
    {
        private readonly WorldMap map;
        private readonly GameObject root;
        private readonly Mesh mesh;
        private readonly Material material;
        private readonly Texture2D paint;
        private readonly List<Vector3> vertices = new List<Vector3>();
        private readonly List<Vector2> uv = new List<Vector2>();
        private readonly List<Color> colors = new List<Color>();
        private readonly List<int> triangles = new List<int>();

        public TerrainView(WorldMap map)
        {
            this.map = map;
            if (!string.IsNullOrWhiteSpace(map.Paint))
            {
                var bytes = Convert.FromBase64String(map.Paint);
                paint = new Texture2D(2, 2, TextureFormat.RGBA32, false);
                if (!paint.LoadImage(bytes))
                {
                    UnityEngine.Object.Destroy(paint);
                    throw new InvalidOperationException("PNG карты не читается.");
                }
                paint.wrapMode = TextureWrapMode.Clamp;
            }
            material = new Material(Resources.Load<Shader>("ElysiaTerrain"));
            material.SetFloat("_Painted", paint == null ? 0 : 1);
            if (paint != null)
                material.SetTexture("_MainTex", paint);

            var xs = new SortedSet<float>();
            var ys = new SortedSet<float>();
            for (var y = 0; y < map.Rows; y++)
                for (var x = 0; x < map.Columns; x++)
                {
                    if (paint == null && !map.IsZone(x, y))
                        continue;
                    map.Boundaries(x, y, xs, ys);
                    var columns = xs.ToArray();
                    var rows = ys.ToArray();
                    for (var row = 0; row + 1 < rows.Length; row++)
                        for (var column = 0; column + 1 < columns.Length; column++)
                            AddTile(columns[column], rows[row], columns[column + 1], rows[row + 1]);
                }

            mesh = new Mesh { name = "Elysia terrain", indexFormat = IndexFormat.UInt32 };
            mesh.SetVertices(vertices);
            mesh.SetUVs(0, uv);
            mesh.SetColors(colors);
            mesh.SetTriangles(triangles, 0);
            vertices.Clear(); uv.Clear(); colors.Clear(); triangles.Clear();
            root = new GameObject("Elysia terrain");
            root.AddComponent<MeshFilter>().sharedMesh = mesh;
            root.AddComponent<MeshRenderer>().sharedMaterial = material;
        }

        public bool Walkable(Vector2 foot)
        {
            var x = Mathf.FloorToInt(foot.x);
            var y = Mathf.FloorToInt(foot.y);
            if (!map.InBounds(x, y))
                return false;
            if (paint == null)
                return map.IsZone(x, y);
            var u = Mathf.Clamp((int)(foot.x / map.Columns * paint.width), 0, paint.width - 1);
            var v = Mathf.Clamp(paint.height - 1 - (int)(foot.y / map.Rows * paint.height), 0, paint.height - 1);
            return paint.GetPixel(u, v).a >= 0.5f;
        }

        public Vector3 Ground(Vector2 point) => new Vector3(point.x, map.Height(point.x, point.y), -point.y);

        private void AddTile(float x, float y, float right, float bottom)
        {
            var height = map.Height((x + right) / 2, (y + bottom) / 2);
            var corners = new[] { new Vector2(x, y), new Vector2(right, y),
                new Vector2(right, bottom), new Vector2(x, bottom) };
            AddQuad(corners[0], corners[1], corners[2], corners[3],
                height, height, new Color(0.40f, 0.52f, 0.30f, 0));
            for (var edge = 0; edge < 4; edge++)
            {
                var a = corners[edge];
                var b = corners[(edge + 1) % 4];
                var length = b - a;
                var outward = new Vector2(length.y, -length.x).normalized * 0.00005f;
                var midpoint = (a + b) / 2 + outward;
                var below = map.Height(midpoint.x, midpoint.y);
                if (below < height - 0.0001f)
                    AddQuad(a, b, b, a, height, below, new Color(0.28f, 0.24f, 0.18f, 1));
            }
        }

        private void AddQuad(Vector2 a, Vector2 b, Vector2 c, Vector2 d, float upper, float lower, Color color)
        {
            var first = vertices.Count;
            AddVertex(a, upper, color); AddVertex(b, upper, color);
            AddVertex(c, lower, color); AddVertex(d, lower, color);
            triangles.Add(first); triangles.Add(first + 1); triangles.Add(first + 2);
            triangles.Add(first); triangles.Add(first + 2); triangles.Add(first + 3);
        }

        private void AddVertex(Vector2 point, float height, Color color)
        {
            vertices.Add(new Vector3(point.x, height, -point.y));
            uv.Add(new Vector2(point.x / map.Columns, 1 - point.y / map.Rows));
            colors.Add(color);
        }

        public void Dispose()
        {
            UnityEngine.Object.Destroy(root);
            UnityEngine.Object.Destroy(mesh);
            UnityEngine.Object.Destroy(material);
            if (paint != null)
                UnityEngine.Object.Destroy(paint);
        }
    }
}
