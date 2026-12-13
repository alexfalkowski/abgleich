package github

import "github.com/alexfalkowski/abgleich/internal/github/internal/api"

// GraphQLResponse aliases [api.GraphQLResponse].
type GraphQLResponse[T any] = api.GraphQLResponse[T]

// Errors aliases the GraphQL failures in [api.Errors].
type Errors = api.Errors
