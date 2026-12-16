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

package grant

import (
	"context"
	"errors"
	"testing"

	"github.com/stretchr/testify/assert"
)

type fixed struct {
	g   *Grant
	err error
}

func (f fixed) Grant(context.Context, string) (*Grant, error) { return f.g, f.err }

func TestReadReturnsTheStoredGrant(t *testing.T) {
	g := &Grant{Pub: []string{"pubsub.WBA123.pressure"}}
	assert.Equal(t, g, Read(fixed{g: g}, "WBA123"))
}

func TestReadTreatsAnErrorAsNoGrant(t *testing.T) {
	assert.Nil(t, Read(fixed{err: errors.New("store down")}, "WBA123"), "a broken store narrows, never widens")
}

func TestNoneGrantsNothing(t *testing.T) {
	assert.Nil(t, Read(None{}, "WBA123"))
}

func TestInVinNamespace(t *testing.T) {
	assert.True(t, InVinNamespace("WBA123", "pubsub.WBA123.pressure"))
	assert.True(t, InVinNamespace("WBA123", "pubsub.WBA123.deep.topic"))
	for _, bad := range []string{"pubsub.>", "pubsub.OTHER.pressure", "pubsub.WBA123", "telemetry.WBA123.x", "pubsub.WBA123. x", ">"} {
		assert.False(t, InVinNamespace("WBA123", bad), bad)
	}
}
