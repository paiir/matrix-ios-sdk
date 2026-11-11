/*
 Copyright 2019 New Vector Ltd

 Licensed under the Apache License, Version 2.0 (the "License");
 you may not use this file except in compliance with the License.
 You may obtain a copy of the License at

 http://www.apache.org/licenses/LICENSE-2.0

 Unless required by applicable law or agreed to in writing, software
 distributed under the License is distributed on an "AS IS" BASIS,
 WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 See the License for the specific language governing permissions and
 limitations under the License.
 */

#import "MXAutoDiscovery.h"

#import "MXRestClient.h"

@interface MXAutoDiscovery ()
{
    MXRestClient *restClient;
}

@end

@implementation MXAutoDiscovery

- (nullable instancetype)initWithUrl:(NSString *)url
{
    self = [super init];
    if (self)
    {
        restClient = [[MXRestClient alloc] initWithHomeServer:url
                            andOnUnrecognizedCertificateBlock:nil];

        // The .well-known/matrix/client API is often just a static file returned with no content type.
        // Make our HTTP client compatible with this behavior
        restClient.acceptableContentTypes = nil;
    }
    return self;
}

- (nullable instancetype)initWithDomain:(NSString *)domain
{
    NSURLComponents *components = [NSURLComponents new];
    components.scheme = @"https";
    components.host = domain;

    return [self initWithUrl:components.URL.absoluteString];
}

- (MXHTTPOperation *)findClientConfig:(void (^)(MXDiscoveredClientConfig * _Nonnull))complete
                              failure:(void (^)(NSError * _Nonnull))failure
{
    MXLogDebug(@"[MXAutoDiscovery] findClientConfig: %@", restClient.homeserver);

    MXHTTPOperation *operation;
    operation = [self wellKnow:^(MXWellKnown *wellKnown) {

        if (!wellKnown.homeServer.baseUrl)
        {
            MXLogDebug(@"[MXAutoDiscovery] findClientConfig: FAIL_PROMPT");
            complete([[MXDiscoveredClientConfig alloc] initWithAction:MXDiscoveredClientConfigActionFailPrompt]);
        }
        else
        {
            if ([self isValidURL:wellKnown.homeServer.baseUrl])
            {
                // Check that HS is a real one
                MXHTTPOperation *operation2 = [self validateHomeserverAndProceed:wellKnown complete:complete];
                [operation mutateTo:operation2];
            }
            else
            {
                MXLogDebug(@"[MXAutoDiscovery] findClientConfig: FAIL_ERROR (invalid homeserver base_url)");
                complete([[MXDiscoveredClientConfig alloc] initWithAction:MXDiscoveredClientConfigActionFailError]);
            }
        }

    } failure:^(NSError *error) {

        NSHTTPURLResponse *urlResponse = [MXHTTPOperation urlResponseFromError:error];
        if (urlResponse)
        {
            if (urlResponse.statusCode == 404)
            {
                MXLogDebug(@"[MXAutoDiscovery] findClientConfig: IGNORE (HTTP code: 404)");
                complete([[MXDiscoveredClientConfig alloc] initWithAction:MXDiscoveredClientConfigActionIgnore]);
            }
            else
            {
                MXLogDebug(@"[MXAutoDiscovery] findClientConfig: FAIL_PROMPT (HTTP code: %@)", @(urlResponse.statusCode));
                complete([[MXDiscoveredClientConfig alloc] initWithAction:MXDiscoveredClientConfigActionFailPrompt]);
            }
        }
        else
        {
            MXLogDebug(@"[MXAutoDiscovery] findClientConfig: IGNORE. Error: %@", error);
            complete([[MXDiscoveredClientConfig alloc] initWithAction:MXDiscoveredClientConfigActionIgnore]);
        }
    }];

    return operation;
}

- (MXHTTPOperation*)wellKnow:(void (^)(MXWellKnown *wellKnown))success
                     failure:(void (^)(NSError *error))failure
{
    MXLogDebug(@"[MXAutoDiscovery] wellKnow: %@", restClient.homeserver);
    return [restClient wellKnow:success failure:failure];
}


#pragma mark - Private methods

- (BOOL)isValidURL:(NSString*)urlString
{
    NSURL *url = [NSURL URLWithString:urlString];
    return (url != nil);
}

- (MXHTTPOperation *)validateHomeserverAndProceed:(MXWellKnown*)wellKnown
                                         complete:(void (^)(MXDiscoveredClientConfig * _Nonnull))complete
{
    restClient = [[MXRestClient alloc] initWithHomeServer:wellKnown.homeServer.baseUrl andOnUnrecognizedCertificateBlock:nil];

    // Ping one CS API to check the HS
    MXHTTPOperation *operation;
    operation = [restClient supportedMatrixVersions:^(MXMatrixVersions *matrixVersions) {

        MXLogDebug(@"[MXAutoDiscovery] validateHomeserverAndProceed: PROMPT. wellKnown: %@", wellKnown);
        complete([[MXDiscoveredClientConfig alloc] initWithAction:MXDiscoveredClientConfigActionPrompt andWellKnown:wellKnown]);

    } failure:^(NSError *error) {
        complete([[MXDiscoveredClientConfig alloc] initWithAction:MXDiscoveredClientConfigActionFailError]);
    }];

    return operation;
}

@end
