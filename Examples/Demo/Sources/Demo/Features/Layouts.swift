import Inertia
import Vapor

struct Layouts: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let layouts = routes.grouped("features", "layouts")
        let pages: [([PathComponent], String)] = [
            (["persistent-layouts"], "PersistentLayouts"),
            (["persistent-layouts", "page-2"], "PersistentLayoutsPageTwo"),
            (["nested-layouts"], "NestedLayouts"),
            (["head"], "Head"),
            (["layout-props"], "LayoutProps"),
        ]
        for (path, component) in pages {
            layouts.get(path) { request async in
                request.inertia.render("Features/Layouts/" + component)
            }
        }
    }
}
