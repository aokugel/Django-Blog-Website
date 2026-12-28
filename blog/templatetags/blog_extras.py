from html import unescape

import markdown as md
from django import template
from django.utils.html import strip_tags
from django.utils.safestring import mark_safe
from django.utils.text import Truncator

from ..models import Post

register = template.Library()

@register.simple_tag
def first_post():
    """The oldest published post, which the About page links to as the origin story."""
    return Post.objects.filter(status=1).order_by('created_on').first()

@register.filter
def markdown(text):
    """Render a post's Markdown. Raw HTML passes through, so older HTML posts still work.
    Posts are only written by the site owner in the admin, so the output is trusted."""
    return mark_safe(md.markdown(text, extensions=['fenced_code', 'tables']))

@register.filter
def excerpt(text, words):
    """A post's opening words as plain text, for the post list and link previews.
    Plain, not marked safe, so the template escapes it wherever it lands."""
    return Truncator(unescape(strip_tags(markdown(text)))).words(words, truncate=' …')
