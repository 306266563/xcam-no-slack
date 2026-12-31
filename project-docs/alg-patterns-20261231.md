# 常见算法套路（Python）

1. **二分**：有序数组查第一个 >= x 的下标
```python
def lower_bound(a, x):
    lo, hi = 0, len(a)
    while lo < hi:
        mid = (lo + hi) // 2
        if a[mid] < x: lo = mid + 1
        else: hi = mid
    return lo
```
2. **前缀和**：区间和 O(1)
```python
pref = [0]
for v in a: pref.append(pref[-1] + v)
# a[l:r] 的和 = pref[r] - pref[l]
```
3. **滑动窗口**：最长不重复子串
```python
def longest_unique(s):
    seen, l, ans = {}, 0, 0
    for r, c in enumerate(s):
        if c in seen and seen[c] >= l: l = seen[c] + 1
        seen[c] = r
        ans = max(ans, r - l + 1)
    return ans
```
4. **堆 Top-K**：小顶堆留最大 k 个
```python
import heapq
def topk(a, k):
    h = []
    for v in a:
        heapq.heappush(h, v)
        if len(h) > k: heapq.heappop(h)
    return h
```
5. **并查集**：带路径压缩
```python
class DSU:
    def __init__(self, n): self.p = list(range(n)); self.sz = [1]*n
    def find(self, x):
        while self.p[x] != x:
            self.p[x] = self.p[self.p[x]]; x = self.p[x]
        return x
    def union(self, a, b):
        a, b = self.find(a), self.find(b)
        if a == b: return False
        if self.sz[a] < self.sz[b]: a, b = b, a
        self.p[b] = a; self.sz[a] += self.sz[b]
        return True
```
6. **BFS 最短路**（无权图）
```python
from collections import deque
def bfs(g, s):
    dist = [-1]*len(g); dist[s] = 0; q = deque([s])
    while q:
        u = q.popleft()
        for v in g[u]:
            if dist[v] < 0: dist[v] = dist[u]+1; q.append(v)
    return dist
```
7. **Dijkstra**（正权）
```python
def dijkstra(g, s):
    import heapq
    INF = float('inf'); d = [INF]*len(g); d[s] = 0; pq = [(0, s)]
    while pq:
        du, u = heapq.heappop(pq)
        if du > d[u]: continue
        for v, w in g[u]:
            if du + w < d[v]: d[v] = du + w; heapq.heappush(pq, (d[v], v))
    return d
```
8. **0/1 背包**
```python
def knap(w, v, cap):
    dp = [0]*(cap+1)
    for i in range(len(w)):
        for c in range(cap, w[i]-1, -1):
            dp[c] = max(dp[c], dp[c-w[i]] + v[i])
    return dp[cap]
```
