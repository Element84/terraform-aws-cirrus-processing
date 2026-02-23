# syntax=docker/dockerfile:1.4
FROM python:3.13-slim-bookworm

WORKDIR /task/wait

# Install dependencies
RUN pip install uv
RUN uv pip install --system awslambdaric 'stactask>=0.6.1'

# Create the Python task script
COPY <<EOF task.py
from typing import Any
import logging
import time
from datetime import datetime, timezone
from stactask import Task
import os

logger = logging.getLogger()

# Set default AWS region
os.environ['AWS_DEFAULT_REGION'] = 'us-west-2'


class Wait(Task):
    name = 'wait'
    description = 'STAC Task that just waits for X seconds'
    version = '0.1.0'

    def process(self, **kwargs: Any) -> list[dict[str, Any]]:
        logger.info('Starting task processing')
        logger.info('Task parameters: %s', self.parameters)

        print(kwargs)
        wait_seconds = kwargs.get('seconds', 1)
        logger.info('Waiting for %d seconds', wait_seconds)
        time.sleep(wait_seconds)
        logger.info('Wait completed')

        processed_items = []
        for item in self.items:
            item_dict = item.to_dict()

            if 'processing:waits' not in item_dict['properties']:
                item_dict['properties']['processing:waits'] = []

            wait_record = {
                'completed_at': datetime.now(timezone.utc).isoformat(),
                'wait_duration_seconds': wait_seconds,
            }
            item_dict['properties']['processing:waits'].append(wait_record)

            processed_items.append(item_dict)

        return processed_items


def handler(event: dict[str, Any], context: Any) -> dict[str, Any]:
    result = Wait.handler(event)
    return result

def cli() -> None:
    Wait.cli()

if __name__ == '__main__':
    cli()
EOF

# Create the entrypoint script
COPY <<EOF entrypoint.sh
#!/bin/bash

if [ -n "\$AWS_LAMBDA_RUNTIME_API" ]; then
    # Running in Lambda
    exec python -m awslambdaric task.handler
else
    # Running in Batch or standalone
    exec python task.py "\$@"
fi
EOF

RUN chmod +x entrypoint.sh

ENTRYPOINT ["/bin/bash", "./entrypoint.sh"]
