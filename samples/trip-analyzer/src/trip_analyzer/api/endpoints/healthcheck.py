# Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#         http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

import json
from fastapi import APIRouter, Request
from fastapi.responses import JSONResponse
from trip_analyzer.config.logging import logger

router = APIRouter()


@router.get(path="/liveness")
async def liveness(request: Request):
    return JSONResponse(status_code=200, content=None)


@router.get(path="")
async def health_check(request: Request):
    logger.info("Healthcheck invoked")
    grpc_client = request.app.state.data_api
    nats_client = request.app.state.nats_client
    is_grpc_connected = await grpc_client.is_healthy()
    is_nats_connected = nats_client.is_connected

    data_api_status = "Up" if is_grpc_connected else "Down"
    nats_status = "Up" if is_nats_connected else "Down"
    app_status = "healthy" if is_grpc_connected else "unhealthy"
    response_status = 200 if is_grpc_connected else 503

    return JSONResponse(
        status_code=response_status,
        content={"status": app_status, "grpc": data_api_status, "nats": nats_status}
    )
