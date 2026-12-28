from datetime import datetime, timezone

import django.utils.timezone
from django.db import migrations, models

# The October 2022 database rebuild stamped every post with the rebuild time.
# Times to the minute come from the December 2021 Wayback Machine capture of the home page.
# Noon times are estimates from clues in the posts and the git history.
DATES = {
    'my-django-blog': (2020, 5, 15, 12, 0),
    'story-behind-this-site': (2020, 5, 22, 12, 0),
    'ok-computer-23-years-later': (2020, 6, 16, 12, 0),
    'introducing-django-unchained-rest-api': (2020, 8, 13, 12, 0),
    'integrating-ansible-django-unchained-code-pipeline': (2020, 8, 30, 12, 0),
    'whats-next-for-django-unchained': (2020, 9, 12, 12, 0),
    'passed-my-redhat-certification': (2020, 12, 7, 12, 0),
    'passed-my-aws-solutions-architect-associate-exam': (2021, 3, 20, 12, 0),
    'promoted': (2021, 5, 5, 23, 47),
    'using-ansible-automate-application-updates': (2021, 6, 18, 12, 42),
    'first-production-experience-terraform': (2021, 9, 13, 0, 38),
    'event-driven-architecture-aws-eventbridge': (2021, 10, 4, 21, 5),
    'using-python-make-api-calls': (2022, 2, 15, 12, 0),
}


def restore_dates(apps, schema_editor):
    Post = apps.get_model('blog', 'Post')
    for slug, date in DATES.items():
        Post.objects.filter(slug=slug).update(created_on=datetime(*date, tzinfo=timezone.utc))


class Migration(migrations.Migration):

    dependencies = [
        ('blog', '0002_comment_parent'),
    ]

    operations = [
        migrations.AlterField(
            model_name='post',
            name='created_on',
            field=models.DateTimeField(default=django.utils.timezone.now),
        ),
        migrations.RunPython(restore_dates, migrations.RunPython.noop),
    ]
