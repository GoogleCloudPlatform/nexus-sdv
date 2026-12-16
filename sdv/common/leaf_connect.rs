// Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//         http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

//! Connecting to the leaf on this VM without connecting to oneself.
//!
//! While the leaf is down, the kernel may pick the leaf's own port as the source port of a
//! connection to it; TCP then joins the socket to itself, and that socket holds the port the
//! leaf needs. On the SDV image the source ports are 4000–5999, the leaf's is 4222 (F53).
//! Such a connection is closed and reported as an error, so the caller retries.
use std::io;
use std::net::TcpStream;

/// Connects to the leaf at `addr`.
pub fn connect(addr: &str) -> io::Result<TcpStream> {
    TcpStream::connect(addr).and_then(refuse_self)
}

/// Passes `stream` on unless it is connected to itself; such a stream is closed.
pub fn refuse_self(stream: TcpStream) -> io::Result<TcpStream> {
    if stream.local_addr()? == stream.peer_addr()? {
        return Err(io::Error::new(
            io::ErrorKind::ConnectionRefused,
            "connected to itself, the leaf is not up yet",
        ));
    }
    Ok(stream)
}
