/*
 Copyright 2019 The Matrix.org Foundation C.I.C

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

#import "MX3PidAddManager.h"

#import "MXSession.h"
#import "MXTools.h"

NSString *const MX3PidAddManagerErrorDomain = @"org.matrix.sdk.MX3PidAddManagerErrorDomain";

@interface MX3PidAddManager()
{
    MXSession *mxSession;

    BOOL doesServerSupportSeparateAddAndBind;
}

/**
 HTTP client dedicated to sending MSISDN token to custom URLs.
 */
@property (nonatomic, strong) MXHTTPClient *msisdnSubmissionHttpClient;

@end

@implementation MX3PidAddManager

- (instancetype)initWithMatrixSession:(MXSession *)session
{
    self = [super init];
    if (self)
    {
        mxSession = session;
    }
    return self;
}

- (void)cancel3PidAddSession:(MX3PidAddSession*)threePidAddSession
{
    MXLogDebug(@"[MX3PidAddManager] cancel3PidAddSession: threePid: %@", threePidAddSession);

    [threePidAddSession.httpOperation cancel];
    threePidAddSession.httpOperation = nil;
}



#pragma mark - Add 3rd-Party Identifier

- (MXHTTPOperation*)authenticationFlowForAdd3PidWithSuccess:(void (^)(NSArray<MXLoginFlow*> * _Nullable flows))success
                                                    failure:(void (^)(NSError * _Nonnull))failure
{
    // Trigger a random request to the API
    // If authentication is required, it will provide the flow in the error response
    return [self->mxSession.matrixRestClient add3PIDOnlyWithSessionId:@"" clientSecret:[MXTools generateSecret] authParams:nil success:^{
        // This should not happen
        success(nil);
    } failure:^(NSError *error) {
        NSHTTPURLResponse *urlResponse = [MXHTTPOperation urlResponseFromError:error];
        if (urlResponse)
        {
            switch (urlResponse.statusCode)
            {
                case 400:
                    // No required authentication
                    success(nil);
                    break;

                case 401:
                {
                    // Extract authentication flows
                    MXAuthenticationSession *authSession;
                    MXJSONModelSetMXJSONModel(authSession, MXAuthenticationSession, error.userInfo[MXHTTPClientErrorResponseDataKey]);
                    success(authSession.flows);
                    break;
                }

                default:
                    failure(error);
                    break;
            }
        }
        else
        {
            failure(error);
        }
    }];
}


#pragma mark - Add Email

- (MX3PidAddSession*)startAddEmailSessionWithEmail:(NSString*)email
                                          nextLink:(nullable NSString*)nextLink
                                           success:(void (^)(void))success
                                           failure:(void (^)(NSError * _Nonnull))failure
{
    MX3PidAddSession *threePidAddSession = [[MX3PidAddSession alloc] initWithMedium:kMX3PIDMediumEmail andAddress:email];

    MXLogDebug(@"[MX3PidAddManager] startAddEmailSessionWithEmail: threePid: %@", threePidAddSession);

    threePidAddSession.httpOperation = [self checkMatrixVersionsForAdding3PidWithSuccess:^{

        MXHTTPOperation *operation = [self->mxSession.matrixRestClient requestTokenForEmail:email isDuringRegistration:NO clientSecret:threePidAddSession.clientSecret sendAttempt:threePidAddSession.sendAttempt++ nextLink:nextLink success:^(NSString *sid) {

            MXLogDebug(@"[MX3PidAddManager] startAddEmailSessionWithEmail: DONE: threePid: %@", threePidAddSession);

            threePidAddSession.httpOperation = nil;

            threePidAddSession.sid = sid;
            success();

        } failure:^(NSError *error) {
            threePidAddSession.httpOperation = nil;
            failure(error);
        }];

        
        [threePidAddSession.httpOperation mutateTo:operation];
        
    } failure:^(NSError * _Nonnull error) {
        threePidAddSession.httpOperation = nil;
        failure(error);
    }];

    return threePidAddSession;
}

- (void)tryFinaliseAddEmailSession:(MX3PidAddSession*)threePidAddSession
                           success:(void (^)(void))success
                           failure:(void (^)(NSError * _Nonnull))failure
{
    [self tryFinaliseAddEmailSession:threePidAddSession authParams:nil success:success failure:failure];
}

- (void)tryFinaliseAddEmailSession:(MX3PidAddSession*)threePidAddSession
                      withPassword:(nullable NSString*)password
                           success:(void (^)(void))success
                           failure:(void (^)(NSError * _Nonnull))failure
{
    // Make a first request to start user-interactive authentication
    MXWeakify(self);
    [self tryFinaliseAddEmailSession:threePidAddSession authParams:nil success:success failure:^(NSError * _Nonnull error) {
        MXStrongifyAndReturnIfNil(self);

        NSDictionary *authParams = [self authParamsFromError:error andPassword:password];
        if (authParams)
        {
            // Retry but authenticated
            [self tryFinaliseAddEmailSession:threePidAddSession authParams:authParams success:success failure:failure];
        }
        else
        {
            failure(error);
        }
    }];
}

- (void)tryFinaliseAddEmailSession:(MX3PidAddSession*)threePidAddSession
                        authParams:(nullable NSDictionary*)authParams
                           success:(void (^)(void))success
                           failure:(void (^)(NSError * _Nonnull))failure
{
    MXLogDebug(@"[MX3PidAddManager] tryFinaliseAddEmailSession: threePid: %@", threePidAddSession);

    NSParameterAssert([threePidAddSession.medium isEqualToString:kMX3PIDMediumEmail]);

    if (threePidAddSession.httpOperation || !threePidAddSession.sid)
    {
        NSError *error = [NSError errorWithDomain:MX3PidAddManagerErrorDomain
                                             code:MX3PidAddManagerErrorDomainErrorInvalidParameters
                                         userInfo:nil];
        failure(error);
        return;
    }

    if (doesServerSupportSeparateAddAndBind)
    {
        // https://gist.github.com/jryans/839a09bf0c5a70e2f36ed990d50ed928#2b-adding-a-3pid-to-hs-account-after-registration-post-msc2290
        threePidAddSession.httpOperation = [mxSession.matrixRestClient add3PIDOnlyWithSessionId:threePidAddSession.sid clientSecret:threePidAddSession.clientSecret authParams:authParams success:^{

            MXLogDebug(@"[MX3PidAddManager] tryFinaliseAddEmailSession: DONE: threePid: %@", threePidAddSession);

            threePidAddSession.httpOperation = nil;
            success();

        } failure:^(NSError *error) {
            threePidAddSession.httpOperation = nil;
            failure(error);
        }];
    }
    else
    {
        // https://gist.github.com/jryans/839a09bf0c5a70e2f36ed990d50ed928#2a-adding-a-3pid-to-hs-account-after-registration-pre-msc2290
        threePidAddSession.httpOperation = [mxSession.matrixRestClient add3PID:threePidAddSession.sid clientSecret:threePidAddSession.clientSecret bind:NO success:^{
            threePidAddSession.httpOperation = nil;

            MXLogDebug(@"[MX3PidAddManager] tryFinaliseAddEmailSession: DONE: threePid: %@", threePidAddSession);

            success();

        } failure:^(NSError *error) {
            threePidAddSession.httpOperation = nil;
            failure(error);
        }];
    }
}


#pragma mark - Add MSISDN

- (MX3PidAddSession*)startAddPhoneNumberSessionWithPhoneNumber:(NSString*)phoneNumber
                                                   countryCode:(nullable NSString*)countryCode
                                                       success:(void (^)(void))success
                                                       failure:(void (^)(NSError * _Nonnull))failure
{
    MX3PidAddSession *threePidAddSession = [[MX3PidAddSession alloc] initWithMedium:kMX3PIDMediumMSISDN andAddress:phoneNumber];
    threePidAddSession.countryCode = countryCode;

    MXLogDebug(@"[MX3PidAddManager] startAddPhoneNumberSessionWithPhoneNumber: threePid: %@", threePidAddSession);

    threePidAddSession.httpOperation = [self checkMatrixVersionsForAdding3PidWithSuccess:^{

        MXHTTPOperation *operation = [self->mxSession.matrixRestClient requestTokenForPhoneNumber:phoneNumber isDuringRegistration:NO countryCode:countryCode clientSecret:threePidAddSession.clientSecret sendAttempt:threePidAddSession.sendAttempt++ nextLink:nil success:^(NSString *sid, NSString *msisdn, NSString *submitUrl) {

            MXLogDebug(@"[MX3PidAddManager] startAddPhoneNumberSessionWithPhoneNumber: DONE: threePid: %@", threePidAddSession);

            threePidAddSession.httpOperation = nil;

            threePidAddSession.sid = sid;
            threePidAddSession.submitUrl = submitUrl;
            success();

        } failure:^(NSError *error) {
            threePidAddSession.httpOperation = nil;
            failure(error);
        }];
    
        [threePidAddSession.httpOperation mutateTo:operation];

    } failure:^(NSError * _Nonnull error) {
        threePidAddSession.httpOperation = nil;
        failure(error);
    }];

    return threePidAddSession;
}

- (void)finaliseAddPhoneNumberSession:(MX3PidAddSession*)threePidAddSession
                            withToken:(NSString*)token
                              success:(void (^)(void))success
                              failure:(void (^)(NSError * _Nonnull))failure
{
    [self finaliseAddPhoneNumberSession:threePidAddSession withToken:token authParams:nil success:success failure:failure];
}

- (void)finaliseAddPhoneNumberSession:(MX3PidAddSession*)threePidAddSession
                            withToken:(NSString*)token
                             password:(nullable NSString*)password
                              success:(void (^)(void))success
                              failure:(void (^)(NSError * _Nonnull))failure
{
    // Make a first request to start user-interactive authentication
    MXWeakify(self);
    [self finaliseAddPhoneNumberSession:threePidAddSession withToken:token authParams:nil success:success failure:^(NSError * _Nonnull error) {
        MXStrongifyAndReturnIfNil(self);

        NSDictionary *authParams = [self authParamsFromError:error andPassword:password];
        if (authParams)
        {
            // Retry but authenticated
            [self finaliseAddPhoneNumberSession:threePidAddSession withToken:token authParams:authParams success:success failure:failure];
        }
        else
        {
            failure(error);
        }
    }];
}

- (void)finaliseAddPhoneNumberSession:(MX3PidAddSession*)threePidAddSession
                            withToken:(NSString*)token
                           authParams:(nullable NSDictionary*)authParams
                              success:(void (^)(void))success
                              failure:(void (^)(NSError * _Nonnull))failure
{
    MXLogDebug(@"[MX3PidAddManager] finaliseAddPhoneNumberSession: threePid: %@", threePidAddSession);

    NSParameterAssert([threePidAddSession.medium isEqualToString:kMX3PIDMediumMSISDN]);

    if (threePidAddSession.httpOperation || !threePidAddSession.sid)
    {
        NSError *error = [NSError errorWithDomain:MX3PidAddManagerErrorDomain
                                             code:MX3PidAddManagerErrorDomainErrorInvalidParameters
                                         userInfo:nil];
        failure(error);
        return;
    }

    MXWeakify(self);
    threePidAddSession.httpOperation = [self submitValidationToken:token for3PidAddSession:threePidAddSession success:^{
        MXStrongifyAndReturnIfNil(self);

        MXHTTPOperation *operation;
        if (self->doesServerSupportSeparateAddAndBind)
        {
            // https://gist.github.com/jryans/839a09bf0c5a70e2f36ed990d50ed928#2b-adding-a-3pid-to-hs-account-after-registration-post-msc2290
            operation = [self->mxSession.matrixRestClient add3PIDOnlyWithSessionId:threePidAddSession.sid clientSecret:threePidAddSession.clientSecret authParams:authParams success:^{

                MXLogDebug(@"[MX3PidAddManager] finaliseAddPhoneNumberSession: DONE: threePid: %@", threePidAddSession);

                threePidAddSession.httpOperation = nil;
                success();

            } failure:^(NSError *error) {
                threePidAddSession.httpOperation = nil;
                failure(error);
            }];
        }
        else
        {
            // https://gist.github.com/jryans/839a09bf0c5a70e2f36ed990d50ed928#2a-adding-a-3pid-to-hs-account-after-registration-pre-msc2290
            operation = [self->mxSession.matrixRestClient add3PID:threePidAddSession.sid clientSecret:threePidAddSession.clientSecret bind:NO success:^{

                MXLogDebug(@"[MX3PidAddManager] finaliseAddPhoneNumberSession: DONE: threePid: %@", threePidAddSession);

                threePidAddSession.httpOperation = nil;
                success();

            } failure:^(NSError *error) {
                threePidAddSession.httpOperation = nil;
                failure(error);
            }];
        }
        
        [threePidAddSession.httpOperation mutateTo:operation];

    } failure:^(NSError *error) {
        threePidAddSession.httpOperation = nil;
        failure(error);
    }];
}


#pragma mark - Private methods -

- (MXHTTPOperation *)checkMatrixVersionsForAdding3PidWithSuccess:(void (^)(void))success
                                                          failure:(void (^)(NSError * _Nonnull))failure
{
    MXWeakify(self);
    return [mxSession.matrixRestClient supportedMatrixVersions:^(MXMatrixVersions *matrixVersions) {
        MXStrongifyAndReturnIfNil(self);

        MXLogDebug(@"[MX3PidAddManager] doesServerSupportSeparateAddAndBind: %@", matrixVersions.doesServerSupportSeparateAddAndBind ? @"YES": @"NO");
        self->doesServerSupportSeparateAddAndBind = matrixVersions.doesServerSupportSeparateAddAndBind;

        success();

    } failure:failure];
}

- (nullable MXHTTPOperation *)submitValidationToken:(NSString *)token
                                  for3PidAddSession:(MX3PidAddSession*)threePidAddSession
                                            success:(void (^)(void))success
                                            failure:(void (^)(NSError * _Nonnull))failure
{
    MXLogDebug(@"[MX3PidAddManager] submitValidationToken: for3PidAddSession: %@", threePidAddSession);

    MXHTTPOperation *operation;
    if ([threePidAddSession.medium isEqualToString:kMX3PIDMediumMSISDN]
        && threePidAddSession.submitUrl)
    {
        operation = [self submitMsisdnTokenOtherUrl:threePidAddSession.submitUrl
                                              token:token
                                             medium:threePidAddSession.medium
                                       clientSecret:threePidAddSession.clientSecret
                                                sid:threePidAddSession.sid
                                            success:success
                                            failure:failure];
    }
    else
    {
        MXLogDebug(@"[MX3PidAddManager] submitValidationToken: ERROR: Failed to submit validation token for 3PID: %@, no submit URL", threePidAddSession);

        NSError *error = [NSError errorWithDomain:MX3PidAddManagerErrorDomain
                                             code:MX3PidAddManagerErrorDomainErrorInvalidParameters
                                         userInfo:nil];
        failure(error);
    }

    return operation;
}

/**
 Submits a MSISDN token to an arbitrary URL.

 This is used when submitting the code sent by SMS to a phone number in the
 newer 3PID flow where the homeserver validates 3PID ownership (as part of
 `[MXRestClient requestTokenForPhoneNumber:]`). The homeserver response may
 include a `submit_url` to specify where the token should be sent, and this
 helper can be used to pass the token to this URL.

 @param url the URL to post data to.
 @param token the validation token.
 @param medium the type of the third-party id (see kMX3PIDMediumEmail, kMX3PIDMediumMSISDN).
 @param clientSecret the clientSecret used during the validation request.
 @param sid the validation session id returned by the server.

 @param success A block object called when the operation succeeds.
 @param failure A block object called when the operation fails.
 */
- (MXHTTPOperation *)submitMsisdnTokenOtherUrl:(NSString *)url
                                         token:(NSString*)token
                                        medium:(NSString *)medium
                                  clientSecret:(NSString *)clientSecret
                                           sid:(NSString *)sid
                                       success:(void (^)(void))success
                                       failure:(void (^)(NSError *))failure
{
    MXLogDebug(@"[MX3PidAddManager] submitMsisdnTokenOtherUrl: %@", url);

    NSDictionary *parameters = @{
                                 @"sid": sid,
                                 @"client_secret": clientSecret,
                                 @"token": token
                                 };

    self.msisdnSubmissionHttpClient = [[MXHTTPClient alloc] initWithBaseURL:nil andOnUnrecognizedCertificateBlock:nil];

    MXWeakify(self);
    return [self.msisdnSubmissionHttpClient requestWithMethod:@"POST"
                                                  path:url
                                            parameters:parameters
                                               success:^(NSDictionary *JSONResponse) {
        success();
        MXStrongifyAndReturnIfNil(self);
        self.msisdnSubmissionHttpClient = nil;
    }
                                               failure:^(NSError *error) {
        failure(error);
        MXStrongifyAndReturnIfNil(self);
        self.msisdnSubmissionHttpClient = nil;
    }];
}

/**
 Build auth params when User-Interactive Authentication is required.

 The supported auth flow is "m.login.password".

 @param error the error got from the API request.
 @param password the password to use.
 @return the params to make an authenticated API request.
 */
- (NSDictionary*)authParamsFromError:(NSError*)error andPassword:(nullable NSString*)password
{
    NSDictionary *authParams;
    NSHTTPURLResponse *urlResponse = [MXHTTPOperation urlResponseFromError:error];

    if (urlResponse && urlResponse.statusCode == 401)
    {

        MXAuthenticationSession *authSession;
        MXJSONModelSetMXJSONModel(authSession, MXAuthenticationSession, error.userInfo[MXHTTPClientErrorResponseDataKey]);
        if (authSession && password)
        {
            NSString *userId = self->mxSession.matrixRestClient.credentials.userId;
            authParams = @{
                           @"type": kMXLoginFlowTypePassword,
                           @"identifier": @{
                                   @"type": kMXLoginIdentifierTypeUser,
                                   @"user": userId
                                   },
                           @"session": authSession.session,
                           @"password": password,
                           @"user": userId
                           };
        }
    }

    return authParams;
}

@end
