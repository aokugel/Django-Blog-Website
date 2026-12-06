from django.http import HttpResponse


def healthz(get_response):
    """Answer /healthz before any other middleware runs.

    Kubernetes probes the pod by IP, a Host that ALLOWED_HOSTS would reject with a 400.
    """
    def middleware(request):
        if request.path == '/healthz':
            return HttpResponse('ok')
        return get_response(request)
    return middleware
