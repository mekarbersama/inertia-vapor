import Vapor

extension RoutesBuilder {
    @discardableResult
    public func inertia(
        _ path: PathComponent...,
        component: String,
        props: [String: any InertiaProp] = [:]
    ) -> Route {
        get(path) { request async in
            request.inertia.render(component, props: props)
        }
    }
}
