// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Builds chunk meshes on background threads, so the main thread never stalls on terrain.
//
// Before: ChunkMesh::generateMeshData ran on the main thread inside WorldRenderer::update, a few
// milliseconds per chunk, budgeted per frame (4 ms) - so walking into new terrain still hitched.
// Now the main thread only (1) copies the chunk and its four neighbours' blocks into a private
// snapshot, which is cheap, and (2) later uploads the finished vertex lists to the GPU. The slow part
// in between, turning blocks into faces, runs on worker threads, on the snapshot, so nothing the world
// does meanwhile can be seen half-way (and nothing here touches OpenGL).
//
// What a worker reads besides its snapshot: the block / fluid / texture-layer registries and a few
// settings (Fast leaves, connected glass). Those are filled while the mods load and when the textures
// are built; WorldRenderer::clear() waits for every running job before they change, and nothing is
// meshed between. A mod that registers a NEW block while a world is running is not supported for this
// reason (it never was safe for the generator threads either).
//
// BS_MESH_THREADS=0 meshes on the main thread as before; a number sets the thread count.

#include "ChunkData.h"
#include "WorkerPriority.h"
#include "ChunkMesh.h"
#include "Types.h"
#include "World.h"
#include <atomic>
#include <condition_variable>
#include <cstdlib>
#include <deque>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

class MeshWorker {
public:
    // The chunk and the eight around it, copied and linked to each other (not to the world). Corner cells of the
    // mesh (ambient occlusion, light) look at the diagonal chunks too, so all nine are needed for the same picture.
    struct Snapshot {
        std::unique_ptr<ChunkData> cell[9];   // index (dx+1) + (dz+1)*3; the middle one (4) is the chunk itself
    };
    struct Result {
        World::ChunkCoord coord;
        std::unique_ptr<ChunkMesh> mesh;      // holds the finished vertex lists (never uploaded itself)
        int band = 0;                         // 0 = the column's own 0..255; else a band above or below it
    };

    explicit MeshWorker(int threads) {
        for (int i = 0; i < threads; ++i) m_threads.emplace_back([this] { workerpriority::lower(); loop(); });
    }
    ~MeshWorker() {
        { std::lock_guard<std::mutex> l(m_mutex); m_stop = true; }
        m_wake.notify_all();
        for (auto& t : m_threads) t.join();
    }
    MeshWorker(const MeshWorker&) = delete;
    MeshWorker& operator=(const MeshWorker&) = delete;

    static int defaultThreads() {
        if (const char* e = std::getenv("BS_MESH_THREADS")) { if (*e) return std::max(0, std::min(8, std::atoi(e))); }
        const int cores = static_cast<int>(std::thread::hardware_concurrency());
        // leave the main thread and the graphics driver a core each; at least 1, at most 4
        return std::max(1, std::min(4, cores - 2));
    }

    // Copies `c` and its loaded neighbours. Main thread only (the world isn't thread-safe).
    static std::unique_ptr<Snapshot> snapshot(const ChunkData& c) {
        auto s = std::make_unique<Snapshot>();
        for (int dz = -1; dz <= 1; ++dz) for (int dx = -1; dx <= 1; ++dx) {
            // the same walk ChunkData::resolve makes: sideways in x first, then in z
            const ChunkData* real = &c;
            if (dx < 0) real = real->neighbors[1]; else if (dx > 0) real = real->neighbors[0];
            if (real && dz < 0) real = real->neighbors[5]; else if (real && dz > 0) real = real->neighbors[4];
            if (!real) continue;
            s->cell[(dx + 1) + (dz + 1) * 3] = std::make_unique<ChunkData>(*real);
        }
        for (int dz = 0; dz < 3; ++dz) for (int dx = 0; dx < 3; ++dx) {
            ChunkData* d = s->cell[dx + dz * 3].get();
            if (!d) continue;
            for (int i = 0; i < 6; ++i) d->neighbors[i] = nullptr;
            if (dx < 2) d->neighbors[0] = s->cell[dx + 1 + dz * 3].get();
            if (dx > 0) d->neighbors[1] = s->cell[dx - 1 + dz * 3].get();
            if (dz < 2) d->neighbors[4] = s->cell[dx + (dz + 1) * 3].get();
            if (dz > 0) d->neighbors[5] = s->cell[dx + (dz - 1) * 3].get();
        }
        return s;
    }

    void submit(const World::ChunkCoord& coord, std::unique_ptr<Snapshot> snap, int lod = 0, int band = 0) {
        { std::lock_guard<std::mutex> l(m_mutex); m_jobs.push_back(Job{coord, std::move(snap), lod, band}); ++m_pending; }
        m_wake.notify_one();
    }
    // Finished meshes (main thread collects them and uploads)
    std::vector<Result> takeFinished() {
        std::vector<Result> out;
        std::lock_guard<std::mutex> l(m_mutex);
        out.swap(m_done);
        m_pending -= static_cast<int>(out.size());
        return out;
    }
    // Jobs submitted and not yet collected
    int pending() const { std::lock_guard<std::mutex> l(m_mutex); return m_pending; }
    // Throws away queued jobs, waits for running ones, drops their results (leaving a world, rebuilding textures)
    void drain() {
        std::unique_lock<std::mutex> l(m_mutex);
        m_pending -= static_cast<int>(m_jobs.size());
        m_jobs.clear();
        m_idle.wait(l, [this] { return m_running == 0; });
        m_pending -= static_cast<int>(m_done.size());
        m_done.clear();
    }
    int threadCount() const { return static_cast<int>(m_threads.size()); }

private:
    struct Job { World::ChunkCoord coord; std::unique_ptr<Snapshot> snap; int lod = 0; int band = 0; };

    void loop() {
        for (;;) {
            Job job;
            {
                std::unique_lock<std::mutex> l(m_mutex);
                m_wake.wait(l, [this] { return m_stop || !m_jobs.empty(); });
                if (m_stop) return;
                job = std::move(m_jobs.front());
                m_jobs.pop_front();
                ++m_running;
            }
            auto mesh = std::make_unique<ChunkMesh>();
            mesh->generateMeshData(*job.snap->cell[4], true, job.lod);
            job.snap.reset();
            {
                std::lock_guard<std::mutex> l(m_mutex);
                m_done.push_back(Result{job.coord, std::move(mesh), job.band});
                --m_running;
            }
            m_idle.notify_all();
        }
    }

    std::vector<std::thread> m_threads;
    mutable std::mutex m_mutex;
    std::condition_variable m_wake, m_idle;
    std::deque<Job> m_jobs;
    std::vector<Result> m_done;
    int m_running = 0;
    int m_pending = 0;
    bool m_stop = false;
};
