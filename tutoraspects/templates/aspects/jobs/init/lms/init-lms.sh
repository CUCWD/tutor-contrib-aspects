# Create a DOT applicaton so Superset can use Open edX authenticatioon
./manage.py lms manage_user superset superset@apache
./manage.py lms create_dot_application \
    --grant-type authorization-code \
    --redirect-uris "{% if ENABLE_HTTPS %}https{% else %}http{% endif %}://{{ SUPERSET_HOST }}/oauth-authorized/openedxsso" \
    --client-id {{ SUPERSET_OAUTH2_CLIENT_ID }} \
    --client-secret {{ SUPERSET_OAUTH2_CLIENT_SECRET }} \
    --scopes "user_id" \
    superset-sso superset
./manage.py lms create_dot_application \
    --grant-type authorization-code \
    --redirect-uris "http://{{ SUPERSET_HOST }}:{{SUPERSET_PORT}}/oauth-authorized/openedxsso" \
    --client-id {{ SUPERSET_OAUTH2_CLIENT_ID_DEV }} \
    --client-secret {{ SUPERSET_OAUTH2_CLIENT_SECRET }} \
    --scopes "user_id" \
    superset-sso-dev superset

{% if RUN_RALPH %}
cat > /tmp/erb_config.json <<EOF
{
  "model": "event_routing_backends.RouterConfiguration",
  "data":
  [
    {
      "enabled": true,
      "backend_name": "xAPI",
    "route_url": "{% if RUN_RALPH %}http://ralph:{{ RALPH_PORT }}{% else %}{% if RALPH_RUN_HTTPS %}https://{% else %}http://{% endif %}{{ RALPH_HOST }}{% endif %}/xAPI/",
      "auth_scheme": "Basic",
      "username": "{{ RALPH_LMS_USERNAME }}",
      "password": "{{ RALPH_LMS_PASSWORD }}"
    }
  ]
}
EOF

./manage.py lms manage_user tutor-contrib-aspects aspects@axim --unusable-password
./manage.py lms populate_model -f /tmp/erb_config.json -u tutor-contrib-aspects
{% elif RUN_VECTOR %}
# Disabling the Ralph service does not disable an existing database route.
# Keep xAPI transformation/logging enabled for Vector; disable only the route
# previously created for the internal Ralph service, preserving other LRS routes.
./manage.py lms shell <<'PY'
from edx_django_utils.cache.utils import TieredCache, get_cache_key
from event_routing_backends.models import RouterConfiguration

ralph_url = "http://ralph:{{ RALPH_PORT }}/xAPI/"
routers = list(RouterConfiguration.objects.current_set().filter(
    backend_name=RouterConfiguration.XAPI_BACKEND,
    route_url=ralph_url,
    enabled=True,
))
for router in routers:
    router.enabled = False
    # ConfigurationModel.save() appends a revision, preserving the audit history.
    router.save()
    print(f"Disabled internal Ralph route: {ralph_url}")

# RouterConfiguration maintains a backend-wide cache in addition to the
# per-route ConfigurationModel caches invalidated by save().
# The model uses "xAPI", while the default tracking backend is named "xapi".
for backend_name in (RouterConfiguration.XAPI_BACKEND, "xapi"):
    TieredCache.delete_all_tiers(get_cache_key(
        namespace="event_routing_backends",
        resource=backend_name,
    ))
PY
{% endif %}
