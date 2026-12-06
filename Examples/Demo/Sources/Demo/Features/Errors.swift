import Inertia
import Vapor

struct Errors: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let errors = routes.grouped("features", "errors")
        errors.inertia("http-exceptions", component: "Features/Errors/HttpExceptions")
        errors.inertia("network-errors", component: "Features/Errors/NetworkErrors")
        for (slug, status) in [("403", 403), ("404", 404), ("500", 500), ("unhandled", 418)] {
            errors.get("http-exceptions", .constant(slug)) { _ -> Response in
                throw Abort(.init(statusCode: status))
            }
        }
    }
}
