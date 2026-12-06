import Inertia
import Vapor

struct Prefetching: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let prefetch = routes.grouped("features", "prefetching")
        for (slug, component) in [
            ("link-prefetch", "LinkPrefetch"),
            ("stale-while-revalidate", "StaleWhileRevalidate"),
            ("manual-prefetch", "ManualPrefetch"),
            ("cache-management", "CacheManagement"),
        ] {
            prefetch.inertia(.constant(slug), component: "Features/Prefetching/" + component)
        }
    }
}
